# Spring PetClinic - Docker, Kubernetes, Helm ve CI/CD

Bu repo [spring-projects/spring-petclinic](https://github.com/spring-projects/spring-petclinic) projesinin fork'u. Uygulama koduna dokunmadım, üstüne şunları ekledim:

- Dockerfile (multi-stage)
- docker-compose ile uygulama + PostgreSQL
- minikube üzerinde çalışan Kubernetes manifestleri
- Aynı manifestlerden yazılmış bir Helm chart
- GitHub Actions ile test, imaj build/push ve minikube'a deploy

## Gerekenler

- Docker
- minikube, kubectl
- Helm

Ben WSL (Ubuntu) üzerinde, minikube'u docker driver ile çalıştırarak denedim.

## Docker

```bash
docker build -t petclinic:0.0.1 .
```

İlk stage'de JDK imajında Maven ile jar oluşturuluyor, ikinci stage'e sadece jar kopyalanıyor ve JRE imajı üzerinde çalışıyor. Container root olmayan bir kullanıcıyla (`user1`) çalışıyor.

## Docker Compose

```bash
docker compose up --build
```

Uygulama http://localhost:8080 adresinde açılıyor. Postgres healthcheck'ten geçmeden uygulama başlamıyor.

Kullanıcı adı, şifre ve veritabanı adı için `.env` dosyası kullanılabilir. Dosya yoksa hepsi `petclinic` olarak alınıyor. `.env` repoya eklenmiyor.

```
POSTGRES_USER=petclinic
POSTGRES_PASSWORD=petclinic
POSTGRES_DB=petclinic
```

Not: Servis adının `postgres` olması ve 5432 portunun açık olması bilerek böyle. Projedeki `PostgresIntegrationTests` testi bu compose dosyasını kullanıyor ve servisi bu isimle arıyor.

Kapatmak için `docker compose down`, veriyi de silmek için `docker compose down -v`.

## Kubernetes (minikube)

```bash
minikube start --driver=docker
minikube addons enable ingress

# imajı minikube'un içine at
docker build -t petclinic:0.0.1 .
minikube image load petclinic:0.0.1

kubectl create namespace petclinic

# secret repoda yok, elle oluşturuluyor
kubectl create secret generic db-secret -n petclinic \
  --from-literal=POSTGRES_USER=petclinic \
  --from-literal=POSTGRES_PASSWORD=<sifre> \
  --from-literal=POSTGRES_DB=petclinic

kubectl apply -f kubernetes/
kubectl get pods -n petclinic -w
```

`kubernetes/` klasöründekiler:

| Dosya | Ne işe yarıyor |
|---|---|
| app-deployment.yaml | Uygulama. Ayarları ConfigMap'ten, şifreyi Secret'tan alıyor. 8080 portuna tcpSocket probe'ları var |
| db-deployment.yaml | PostgreSQL 17, veri PVC'de |
| app-service.yaml, db-service.yaml | ClusterIP servisler. Uygulama veritabanına `db` adıyla bağlanıyor |
| configmap.yaml | Spring profili ve veritabanı adresi |
| db-pvc.yaml | Veritabanı için 1Gi disk |
| ingress.yaml | `petclinic.deneme` host'unu uygulamaya yönlendiriyor |
| nodeport-service.yaml | Test için, 30031 portu |
| limitrange.yaml, resourcequota.yaml | Namespace için varsayılan ve toplam kaynak sınırları |

### Erişim

En kolayı port-forward:

```bash
kubectl port-forward -n petclinic svc/petclinic 9090:8080
```

Ingress ile denemek için ayrı bir terminalde `minikube tunnel` açık kalmalı ve hosts dosyasına (Windows'ta `C:\Windows\System32\drivers\etc\hosts`) şu satır eklenmeli:

```
127.0.0.1 petclinic.deneme
```

Sonra tarayıcıdan http://petclinic.deneme. WSL içinden tunnel olmadan da denenebilir:

```bash
curl -H "Host: petclinic.deneme" http://$(minikube ip)
```

## Helm

Chart `helm/` klasöründe. Template'ler `kubernetes/` klasöründeki dosyalarla aynı, sadece namespace, imaj, replica sayısı, host ve disk boyutu values'tan geliyor. Secret chart'ın içinde değil, kurulumdan önce yukarıdaki gibi elle oluşturulması lazım.

```bash
kubectl create namespace petclinic-helm
# db-secret'ı bu namespace'te de oluştur

helm lint ./helm
helm upgrade --install petclinic ./helm -n petclinic-helm --wait --timeout 5m
```

`kubectl apply` ile kurulan sürüm aynı cluster'da çalışıyorsa host çakışıyor, Ingress controller ikinci Ingress'i kabul etmiyor. O durumda farklı bir host vermek gerekiyor:

```bash
helm upgrade --install petclinic ./helm -n petclinic-helm \
  --set ingress.host=helm.petclinic.deneme --wait
```

Değerler upgrade'de tekrar verilmezse values.yaml'daki varsayılana dönüyor, o yüzden `--set` ile verilenleri her upgrade'de tekrar yazmak gerekiyor.

Geri almak için:

```bash
helm history petclinic -n petclinic-helm
helm rollback petclinic <revision> -n petclinic-helm
```

## CI/CD

`.github/workflows/ci.yml` main ve `feature/**` dallarına push'ta ve main'e açılan PR'larda çalışıyor. Üç job var, sırayla çalışıyorlar:

1. **test**: Java 17 kurup `./mvnw -B verify` çalıştırıyor.
2. **docker**: Docker Hub'a login olup imajı build edip push'luyor.
3. **deploy**: Runner'da minikube açıyor (ingress addon'u ile), secret'ı oluşturuyor, chart'ı Docker Hub'daki imajla kuruyor ve `curl` ile uygulamanın cevap verip vermediğine bakıyor. Hata olursa pod'ların durumunu loga basıyor.

Repo ayarlarında (Settings > Secrets and variables > Actions) şunların olması gerekiyor:

| Ad | Tür | Ne |
|---|---|---|
| DOCKERHUB_USERNAME | variable | Docker Hub kullanıcı adı |
| IMAGE_NAME | variable | Örn. `kullanici/petclinic` |
| DOCKERHUB_PASSWORD | secret | Docker Hub access token (şifre değil) |
| POSTGRES_PASSWORD | secret | Deploy job'ındaki veritabanı şifresi |

## Bilinen eksikler

- İmaj tag'siz push'lanıyor, yani hep `latest`. Commit SHA ile tag'lemek daha doğru olur.
- Veritabanı Deployment'ı RollingUpdate kullanıyor. Disk ReadWriteOnce olduğu için `Recreate` olması daha doğru.
- PR'larda da docker job'ı çalışıyor, push sadece main'de yapılmalı.
- ingress-nginx projesi Mart 2026'da emekliye ayrıldı. minikube'da hala çalışıyor ama ileride Gateway API'ye geçmek gerekir.
- `.dockerignore` yok, build context'e her şey gidiyor.
