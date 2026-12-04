# Despliegue de Artemis con Argo CD y Kubernetes (GitOps)

- **Repositorio de manifiestos (público, fuente de verdad):** `https://github.com/EnzoCortez/artemis-gitops`
  - `k8s/deployment.yml`: Deployment con 2 réplicas, labels/selectors, requests/limits y puerto 8000.
  - `k8s/service.yml`: Service NodePort (80 → 8000, nodePort 30080).
  - `k8s/hpa.yml`: HPA de 2 a 5 réplicas, objetivo de CPU 50 %.
  - `argocd/application.yml`: aplicación de Argo CD con Automated Sync.
- **Código y Dockerfile de la imagen:** este repositorio (privado).

Todos los comandos se ejecutan en **PowerShell** con Docker Desktop abierto.

## 1. Activar Kubernetes en Docker Desktop

*Settings → Kubernetes → Enable Kubernetes*. Si pide elegir el tipo de clúster, usa **kubeadm**: así el clúster usa las imágenes construidas con `docker build` sin necesidad de un registry. Luego *Apply & restart*.

```powershell
kubectl config use-context docker-desktop
kubectl get nodes          # debe mostrar el nodo en estado Ready
```

## 2. Construir la imagen de la aplicación

```powershell
git clone -b gitops-argocd https://github.com/EnzoCortez/artemis_scaffold_ci.git
cd artemis_scaffold_ci
docker build -t artemis:1.0 .
docker images artemis
```

## 3. Instalar Metrics Server (necesario para el HPA)

```powershell
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
'[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' | Out-File -Encoding ascii patch.json
kubectl patch deployment metrics-server -n kube-system --type=json --patch-file patch.json
kubectl -n kube-system rollout status deployment metrics-server
kubectl top nodes          # tras ~1 minuto debe mostrar CPU y memoria
```

`--kubelet-insecure-tls` hace falta en Docker Desktop porque el certificado del kubelet es autofirmado.

## 4. Instalar Argo CD

```powershell
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd get pods -w      # esperar a que todos estén Running (Ctrl+C para salir)
```

Contraseña inicial del usuario `admin`:

```powershell
$p = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}"
[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p))
```

Abrir la interfaz (dejar esta ventana de PowerShell abierta):

```powershell
kubectl port-forward svc/argocd-server -n argocd 8443:443
```

Entrar a <https://localhost:8443> (aceptar el aviso del certificado) con `admin` y la contraseña.
Se usa el puerto 8443 porque el 8080 lo ocupa Jenkins.

## 5. Crear la aplicación en Argo CD

**Opción A – con el manifiesto (recomendada):**

```powershell
kubectl apply -f https://raw.githubusercontent.com/EnzoCortez/artemis-gitops/main/argocd/application.yml
```

**Opción B – desde la interfaz:** *+ NEW APP*

| Campo | Valor |
|---|---|
| Application Name | `artemis` |
| Project | `default` |
| Sync Policy | **Automatic** + *Prune Resources* + *Self Heal* |
| Sync Options | *Auto-Create Namespace* |
| Repository URL | `https://github.com/EnzoCortez/artemis-gitops.git` |
| Revision | `main` |
| Path | `k8s` |
| Cluster URL | `https://kubernetes.default.svc` |
| Namespace | `artemis` |

Argo CD sincroniza solo: en unos segundos la app pasa a **Synced** y **Healthy**.

## 6. Verificar el despliegue

```powershell
kubectl get all -n artemis
kubectl get hpa -n artemis
```

La aplicación queda accesible en <http://localhost:30080> (pantalla de login de Artemis).

## 7. Probar el escalamiento automático (HPA)

En una ventana de PowerShell, generar carga:

```powershell
kubectl run carga -n artemis --image=busybox:1.36 --restart=Never -- /bin/sh -c "while true; do wget -q -O- http://artemis-service/login/ > /dev/null; done"
```

En otra ventana, observar:

```powershell
kubectl get hpa -n artemis -w
```

El uso de CPU supera el 50 % y las réplicas suben (hasta 5). Al detener la carga, bajan a 2 después de unos 5 minutos (ventana de estabilización del HPA):

```powershell
kubectl delete pod carga -n artemis
```

## 8. Demostrar GitOps (Argo CD detecta los cambios del repositorio)

1. En GitHub, editar `k8s/deployment.yml` en `artemis-gitops`, por ejemplo cambiar `cpu: 500m` por `cpu: 400m` en `limits` o agregar un label `version: "1.1"` en `spec.template.metadata.labels`, y hacer *Commit*.
2. Argo CD revisa el repositorio cada ~3 minutos. Para no esperar, en la interfaz pulsar **REFRESH**.
3. Argo CD aplica el cambio solo y crea Pods nuevos: se ve en la interfaz y con `kubectl get pods -n artemis -w`.
4. **Self Heal:** borrar el Service a mano (`kubectl delete svc artemis-service -n artemis`) y ver cómo Argo CD lo vuelve a crear.

## Nota sobre las réplicas

El Deployment declara `replicas: 2`, pero el HPA las cambia según la carga. Para que Argo CD no "corrija" lo que hace el HPA, la aplicación ignora el campo `/spec/replicas` (`ignoreDifferences` + `RespectIgnoreDifferences=true`).

## Nota sobre la base de datos

En Kubernetes la imagen usa SQLite dentro de cada Pod (modo demostración). Por eso cada réplica tiene su propia base vacía: la pantalla de login carga, pero no hay datos compartidos entre Pods. En producción la aplicación usa SQL Server.
