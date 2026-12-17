# Rapport technique — Projet DevOps Task API

**Dépôt :** [zgarnirawen/devops-task-api](https://github.com/zgarnirawen/devops-task-api)  
**Périmètre :** API REST, conteneurisation, CI/CD, sécurité, Kubernetes et observabilité  
**Statut :** synthèse des fonctionnalités présentes dans le dépôt et des vérifications rapportées pendant le projet.

---

## 1. Introduction et objectifs

Ce projet met en pratique une démarche DevOps autour d'une application de gestion de tâches. Au-delà du développement de l'API, le travail porte sur l'automatisation des tests, les contrôles de sécurité, la construction et la publication d'une image Docker, la préparation de l'exécution sous Kubernetes et l'observabilité.

Les objectifs sont de fournir une API REST persistante, de rendre son exécution reproductible, d'automatiser les contrôles dans GitHub Actions et de faciliter le diagnostic grâce aux métriques, aux logs et aux traces.

Le rapport distingue les fonctionnalités implémentées, les résultats effectivement rapportés et les travaux qui restent à réaliser. La publication d'une image Docker n'est pas assimilée à un déploiement distant.

## 2. Architecture applicative

### 2.1 API REST et persistance

L'application est développée avec FastAPI. Elle expose les opérations CRUD suivantes :

| Méthode | Endpoint | Fonction |
|---|---|---|
| GET | `/health` | Vérification de santé |
| GET | `/tasks` | Liste des tâches |
| POST | `/tasks` | Création d'une tâche |
| GET | `/tasks/{task_id}` | Consultation d'une tâche |
| PUT | `/tasks/{task_id}` | Mise à jour d'une tâche |
| DELETE | `/tasks/{task_id}` | Suppression d'une tâche |
| GET | `/metrics` | Exposition des métriques Prometheus |

Les données sont stockées dans PostgreSQL via SQLAlchemy et psycopg. Pydantic valide les entrées : le titre doit contenir de 1 à 255 caractères et ne peut pas contenir d'octet nul. Les identifiants sont limités à l'intervalle des entiers positifs signés sur 32 bits. Une tâche inexistante entraîne une réponse 404 ; des données invalides sont rejetées avec une réponse 422.

### 2.2 Conteneurisation

Le Dockerfile utilise Python 3.13 slim, installe les dépendances et copie les modules de l'application. Uvicorn s'exécute sous l'utilisateur non privilégié `appuser`.

Docker Compose orchestre l'API, PostgreSQL, Prometheus, Grafana et Jaeger. Des volumes nommés assurent la persistance locale des données PostgreSQL et des données de monitoring. PostgreSQL dispose d'un health check et l'API attend que la base soit saine avant son démarrage.

## 3. Automatisation avec GitHub Actions

Le workflow principal est défini dans `.github/workflows/ci.yml`. Il comporte quatre jobs.

### 3.1 Build et tests

Le job `build-test` prépare Python 3.13, démarre un service PostgreSQL réservé aux tests, installe les dépendances, exécute `pytest -v`, puis construit l'image Docker.

Les tests couvrent le health check et les en-têtes de réponse, les opérations CRUD, les titres invalides, les octets nuls, les limites d'identifiants et la journalisation d'une erreur HTTP 500. La configuration de test utilise une base SQLite en mémoire isolée et des overrides des dépendances FastAPI.

### 3.2 Analyse statique et audit des dépendances

Le job `sast` exécute **Bandit** pour analyser les motifs de code Python présentant des risques et **pip-audit** pour vérifier les dépendances déclarées par rapport aux avis de vulnérabilité connus. Les rapports sont téléversés comme artefacts GitHub Actions.

### 3.3 Analyse dynamique

Le job `dast` dépend de la réussite de `build-test`. Il démarre l'API et PostgreSQL avec Docker Compose, attend que `/health` et `/tasks` répondent, puis lance **OWASP ZAP** sur le document OpenAPI. Le rapport HTML est conservé comme artefact. Le workflow arrête ensuite son environnement de test éphémère.

### 3.4 Publication de l'image

Le job `publish` dépend des jobs `build-test`, `sast` et `dast`. Il est conditionné à un push sur `main` et publie deux tags Docker Hub : `latest` et le SHA du commit. Les secrets GitHub Actions `DOCKERHUB_USERNAME` et `DOCKERHUB_TOKEN` servent à l'authentification au registre.

**Limite actuelle :** le workflow s'arrête à la publication de l'image. Aucun job de déploiement distant sur VM ou cloud n'est présent dans le fichier CI examiné.

## 4. Orchestration Kubernetes

Le répertoire `k8s/` contient les manifestes de l'API et de PostgreSQL.

Le Deployment de l'API définit deux réplicas, un init container qui attend PostgreSQL, des probes readiness/liveness sur `/health`, ainsi que des requests et limits CPU/mémoire. Le Service API est de type NodePort et utilise le port `30080`.

PostgreSQL est défini dans un StatefulSet d'un réplica avec un volume claim template de 1 Gio. Son Service est de type ClusterIP afin de fournir une adresse interne au cluster. Le Deployment de l'API référence un Secret Kubernetes nommé `postgres-secret` pour les paramètres de connexion. Les valeurs réelles ne doivent pas être versionnées.

Le manifeste référence une image Docker précise : lors de la publication d'une nouvelle image, cette référence doit être mise à jour explicitement si l'on souhaite déployer la nouvelle version. La présence des manifestes ne constitue pas, à elle seule, une preuve de déploiement cloud public.

## 5. Observabilité

L'observabilité repose sur trois mécanismes complémentaires : métriques, logs et traces.

### 5.1 Métriques avec Prometheus

L'application expose les métriques HTTP à `/metrics` avec `prometheus-fastapi-instrumentator`. Prometheus collecte ces métriques toutes les cinq secondes sur la cible interne `api:8000`.

Le handler `/metrics` est exclu de l'instrumentation des requêtes afin d'éviter que les scrapes périodiques de Prometheus ne dominent les statistiques applicatives.

### 5.2 Visualisation avec Grafana

Grafana utilise Prometheus comme datasource. Le dashboard provisionné **Task API - Monitoring** contient quatre panneaux :

1. débit des requêtes HTTP ;
2. répartition des requêtes par statut HTTP ;
3. latence au 95e percentile ;
4. répartition par endpoint.

La définition du dashboard est conservée dans un fichier JSON versionné, ce qui rend sa configuration reproductible.

### 5.3 Logs structurés JSON

Le module `logging_config.py` produit des logs JSON contenant le timestamp UTC, le niveau, la méthode et le chemin HTTP, le statut, la durée en millisecondes, l'identifiant de requête et les détails d'exception lorsqu'une erreur survient.

Un UUID est associé à chaque requête et renvoyé dans l'en-tête `X-Request-ID`. Il permet de corréler une réponse visible côté client avec l'événement correspondant dans les logs.

### 5.4 Distributed tracing avec OpenTelemetry et Jaeger

Le module `tracing.py` configure un `TracerProvider`, un `BatchSpanProcessor` et un exporteur OTLP gRPC. FastAPI et SQLAlchemy sont instrumentés. L'API exporte les traces vers Jaeger sur le port interne 4317 ; l'interface Jaeger est exposée sur le port hôte 16686.

La vérification d'intégration rapportée pendant le projet a permis d'observer dans Jaeger des spans HTTP FastAPI et des spans SQLAlchemy associés aux opérations PostgreSQL. Cela confirme que l'instrumentation couvre les requêtes HTTP ainsi que les opérations de base de données.

### 5.5 Complémentarité

| Signal | Utilité |
|---|---|
| Métriques | Identifier les tendances, le débit et l'évolution de la latence |
| Logs | Comprendre un événement précis et corréler une requête |
| Traces | Suivre les opérations instrumentées et leur durée |

## 6. Vérifications et éléments de preuve

Les résultats ci-dessous correspondent aux vérifications rapportées à des étapes précises du projet :

| Élément | Résultat rapporté |
|---|---|
| Tests applicatifs | 14 tests passés pour l'état documenté de la fonctionnalité logs |
| Bandit | Exécution réussie ; aucun problème signalé dans le rapport documenté |
| CI de la PR #29 | Jobs `build-test`, `sast` et `dast` réussis ; `publish` ignoré conformément à sa condition sur les pushes vers `main` |
| DAST | Scan ZAP rapporté avec 120 éléments passés, 0 échec et 0 avertissement |
| Docker | Construction locale de l'image après ajout des modules de logs et de tracing |
| Prometheus | Cible `task-api` observée `UP` et métriques HTTP collectées |
| Grafana | Dashboard provisionné et panneaux chargés |
| Jaeger | Service `task-api` visible ; traces HTTP et spans SQLAlchemy/PostgreSQL observés |
| Kubernetes | Manifestes présents ; leur présence ne prouve pas un déploiement cloud public |

Ces nombres ne sont pas des résultats recalculés au moment de la rédaction. Pour une remise finale, il est recommandé d'ajouter des captures horodatées des exécutions GitHub Actions, des dashboards Prometheus/Grafana et des traces Jaeger.

## 7. Difficultés techniques et solutions

### 7.1 Module de configuration absent de l'image

Lors de l'analyse dynamique, l'image ne contenait pas initialement le module de configuration des logs. Le Dockerfile a été corrigé pour copier `logging_config.py`, puis la construction et les vérifications ont été relancées.

### 7.2 Instrumentation SQLAlchemy

L'instrumentation SQLAlchemy nécessitait la dépendance `greenlet`. Après son ajout aux dépendances, l'image API a été reconstruite et le conteneur API recréé. Les traces ont ensuite montré les opérations SQL associées aux requêtes.

### 7.3 Bruit dans les métriques

Les scrapes réguliers de Prometheus vers `/metrics` peuvent fausser les statistiques HTTP s'ils sont mesurés comme du trafic applicatif ordinaire. L'exclusion de cet endpoint réduit ce biais dans le dashboard.

### 7.4 Différence entre métriques et traces

Prometheus/Grafana et OpenTelemetry/Jaeger répondent à des besoins distincts. Les métriques donnent une vue agrégée, tandis que les traces suivent une exécution et ses opérations instrumentées. Les deux mécanismes ont donc été conservés.

## 8. Limites et perspectives

Les améliorations identifiées sont :

1. ajouter un job de déploiement distant contrôlé après les vérifications CI, avec secrets sécurisés et stratégie de rollback ;
2. réaliser un déploiement sur une VM cloud éligible à une offre gratuite, après validation des contraintes de compte, de région et de capacité ;
3. configurer un reverse proxy, un domaine, HTTPS/TLS et des règles réseau restrictives ;
4. formaliser les sauvegardes et la restauration PostgreSQL ;
5. ajouter des règles d'alerte, des seuils et une politique de rétention ;
6. joindre les captures et rapports horodatés des vérifications finales.

Le déploiement sur VM cloud et l'automatisation du déploiement distant constituent un jalon distinct. Ils ne sont pas présentés comme achevés dans ce rapport.

## 9. Conclusion

Le projet a évolué d'une API REST conteneurisée vers une chaîne DevOps comprenant des tests automatisés, des contrôles de sécurité, la publication d'image, des manifestes Kubernetes et une observabilité par métriques, logs et traces.

Ces réalisations montrent comment fiabiliser le cycle de livraison et améliorer le diagnostic d'une application. La prochaine étape majeure consiste à relier la publication de l'image à un déploiement distant sécurisé et reproductible, puis à documenter les preuves de fonctionnement de bout en bout.
