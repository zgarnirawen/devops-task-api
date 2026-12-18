# Rapport technique détaillé — Projet DevOps Task API

**Étudiante :** Rawen Zgarni  
**Établissement :** École Nationale d'Ingénieurs de Carthage (ENICarthage)  
**Formation :** Génie informatique  
**Année universitaire :** 2026–2027  
**Dépôt :** [zgarnirawen/devops-task-api](https://github.com/zgarnirawen/devops-task-api)  
**Sujet :** Conception, sécurisation, automatisation, déploiement et supervision d'une API REST conteneurisée.

---

## Résumé

Ce projet met en œuvre une démarche DevOps autour d'une API REST de gestion de tâches développée avec FastAPI et Python 3.13. L'application utilise PostgreSQL 17 pour la persistance des données et expose les opérations CRUD classiques. Le travail dépasse le développement applicatif : il couvre la conteneurisation, l'orchestration, l'intégration continue, les analyses de sécurité, la publication d'images, le déploiement Kubernetes, le déploiement sur une machine virtuelle AWS EC2 et l'observabilité.

La chaîne GitHub Actions exécute les tests, une analyse statique avec Bandit, un audit des dépendances avec pip-audit, une analyse dynamique avec OWASP ZAP et la construction/publication de l'image Docker. Un job supplémentaire déploie l'image correspondant au SHA du commit sur une instance EC2 via AWS Systems Manager. Le déploiement vérifie l'état de santé de l'API et tente de restaurer l'image précédemment exécutée en cas d'échec.

L'application est également accompagnée de manifestes Kubernetes testés avec kind, et d'une infrastructure d'observabilité composée de Prometheus, Grafana, de journaux JSON et de Jaeger via OpenTelemetry. Le suivi du travail a été organisé à l'aide de GitHub Issues, Pull Requests et GitHub Projects.

Le rapport distingue les mécanismes présents dans le dépôt, les validations rapportées au cours du projet et les limites de l'environnement AWS Academy. Les identifiants temporaires du laboratoire expirent et le service cloud ne doit pas être présenté comme une plateforme de production permanente.

**Mots-clés :** DevOps, FastAPI, Python, PostgreSQL, Docker, Docker Compose, GitHub Actions, CI/CD, Bandit, pip-audit, OWASP ZAP, Docker Hub, Kubernetes, kind, AWS EC2, Systems Manager, Prometheus, Grafana, OpenTelemetry, Jaeger, observabilité.

## Table des matières

1. Introduction générale
2. Présentation et périmètre du projet
3. Architecture et choix technologiques
4. Conception et développement de l'API
5. Gestion du code et organisation du projet
6. Conteneurisation et persistance avec Docker
7. Intégration continue et publication d'images
8. Sécurité applicative et analyse des vulnérabilités
9. Orchestration Kubernetes avec kind
10. Observabilité : métriques, journaux et traces
11. Déploiement cloud sur AWS EC2
12. Déploiement automatisé, vérification et rollback
13. Validation de la persistance des données
14. Difficultés rencontrées et solutions
15. Limites et perspectives
16. Compétences acquises
17. Conclusion générale
18. Annexes et références du suivi GitHub

---

## 1. Introduction générale

### 1.1 Contexte

Le développement logiciel moderne ne se limite plus à produire un programme qui fonctionne sur la machine de son auteur. Une application doit pouvoir être construite de façon reproductible, testée, sécurisée, déployée dans un environnement cible et observée pendant son exécution.

Les pratiques DevOps rapprochent les activités de développement et d'exploitation en s'appuyant sur l'automatisation, la collaboration, la standardisation et le retour d'information continu. Elles cherchent notamment à réduire les erreurs manuelles, à accélérer les cycles de livraison et à rendre les systèmes plus faciles à maintenir.

Ce projet a été conçu comme une mise en pratique de ces principes sur une application de taille maîtrisable, afin de pouvoir étudier en profondeur les étapes du cycle de vie d'un service.

### 1.2 Problématique

Une API peut répondre correctement à des requêtes en développement tout en présentant des défauts lors de son exploitation : régressions après modification, dépendances vulnérables, différence de configuration entre machines, perte de données au redémarrage, incohérence entre réplicas, absence de visibilité sur les performances ou difficulté à restaurer une version fonctionnelle.

La problématique retenue est donc :

**Comment concevoir et exploiter une API REST en mettant en place une chaîne DevOps qui automatise les contrôles, sécurise les artefacts, facilite le déploiement et permet de surveiller le comportement de l'application tout en préservant les données ?**

### 1.3 Objectifs

Les objectifs sont les suivants :

- développer une API REST structurée avec FastAPI ;
- utiliser PostgreSQL pour conserver les données métier ;
- conteneuriser l'application et ses dépendances ;
- orchestrer les services avec Docker Compose ;
- automatiser les tests et les contrôles de sécurité ;
- publier des images Docker identifiables par version ;
- préparer et tester les manifestes Kubernetes ;
- déployer l'application dans un environnement AWS EC2 ;
- mettre en place métriques, journaux structurés et traces ;
- tester la persistance des données ;
- documenter le travail et son évolution à travers GitHub.

### 1.4 Périmètre et distinction des niveaux de réalisation

Le projet comprend plusieurs environnements : le poste local, Docker Compose, un cluster kind local et une instance EC2 de laboratoire. Les mécanismes présents dans un fichier de configuration ne constituent pas à eux seuls une preuve de fonctionnement en production. Les résultats présentés ci-après sont donc associés à leur environnement et au scénario effectivement testé.

Le pipeline comporte désormais un job de déploiement EC2 par SSM. Son exécution dépend de secrets AWS Academy temporaires, de l'état de l'instance et de la disponibilité de Systems Manager. Cette contrainte doit être distinguée d'un déploiement autonome fonctionnant en permanence avec une identité cloud durable.

## 2. Présentation et périmètre du projet

### 2.1 Application

Task API est une API REST de gestion de tâches. Une tâche est identifiée par un identifiant et possède un titre ainsi qu'un état booléen indiquant si elle est terminée.

L'application est développée avec FastAPI. Les données sont stockées dans PostgreSQL au moyen de SQLAlchemy et du pilote psycopg.

### 2.2 Fonctionnalités HTTP

| Méthode | Route | Rôle |
|---|---|---|
| GET | `/health` | Vérifier la réponse de l'application |
| GET | `/tasks` | Lister les tâches |
| POST | `/tasks` | Créer une tâche |
| GET | `/tasks/{task_id}` | Récupérer une tâche |
| PUT | `/tasks/{task_id}` | Modifier une tâche |
| DELETE | `/tasks/{task_id}` | Supprimer une tâche |
| GET | `/metrics` | Exposer les métriques Prometheus |

La documentation interactive générée par FastAPI est accessible sur `/docs`, tandis que le schéma OpenAPI est disponible sur `/openapi.json`.

### 2.3 Périmètre technique

| Domaine | Outils et technologies |
|---|---|
| Backend | FastAPI, Python 3.13, Pydantic |
| Persistance | PostgreSQL 17, SQLAlchemy, psycopg |
| Conteneurs | Docker, Docker Compose |
| Versionnement | Git, GitHub |
| Gestion du travail | GitHub Issues, Pull Requests, Projects |
| Tests | pytest |
| Intégration continue | GitHub Actions |
| SAST et audit | Bandit, pip-audit |
| DAST | OWASP ZAP |
| Registre | Docker Hub |
| Orchestration | Kubernetes, kind |
| Métriques | Prometheus |
| Dashboards | Grafana |
| Logs | Journalisation JSON |
| Traces | OpenTelemetry, Jaeger, OTLP gRPC |
| Cloud | AWS EC2, AWS Systems Manager |

## 3. Architecture et choix technologiques

### 3.1 Architecture applicative

L'API constitue le point d'entrée fonctionnel. Elle valide les requêtes, applique les opérations métier et délègue la persistance à PostgreSQL. L'application expose aussi des métriques, produit des journaux structurés et exporte des traces.

Docker Compose fournit un environnement intégré comprenant l'API, la base de données et les composants d'observabilité. Kubernetes fournit une autre manière d'exécuter et de superviser les composants applicatifs. EC2 héberge une exécution cloud de la pile Compose.

### 3.2 Flux de livraison

Le flux de livraison peut être résumé ainsi :

1. une modification est poussée sur GitHub ;
2. GitHub Actions exécute les tests et les analyses ;
3. si les validations requises réussissent, l'image est publiée sur Docker Hub ;
4. le job de déploiement récupère l'image correspondant au SHA du commit ;
5. AWS Systems Manager transmet la commande à l'instance EC2 ;
6. le service API est recréé sans redémarrer PostgreSQL ni les services de monitoring ;
7. un contrôle HTTP de santé détermine si le déploiement est considéré comme réussi ;
8. en cas d'échec, le workflow tente de restaurer l'image précédemment exécutée.

La publication d'une image et le déploiement de cette image sont deux opérations distinctes. La première produit un artefact versionné ; la seconde modifie l'application en cours d'exécution.

### 3.3 Justification des choix

**FastAPI** fournit une structure adaptée aux API HTTP, la validation des données et la documentation OpenAPI.

**PostgreSQL** apporte une persistance relationnelle partagée. Cette caractéristique devient indispensable lorsque plusieurs réplicas API doivent accéder aux mêmes tâches.

**Docker** standardise l'environnement d'exécution et **Docker Compose** simplifie l'exécution de plusieurs services dépendants.

**GitHub Actions** exécute les contrôles de façon répétable à chaque événement prévu par le workflow.

**Kubernetes** permet de décrire l'état souhaité des composants, de maintenir des réplicas et de gérer les sondes, services et volumes.

**Prometheus, Grafana, les logs JSON et Jaeger** répondent à des besoins complémentaires de supervision et de diagnostic.

**AWS EC2** permet d'exécuter la pile sur une machine virtuelle distante. **Systems Manager** permet d'exécuter des commandes et d'établir des tunnels sans dépendre exclusivement d'une ouverture SSH entrante.

## 4. Conception et développement de l'API

### 4.1 Organisation du code

Les responsabilités du backend sont réparties entre plusieurs modules :

| Fichier | Responsabilité |
|---|---|
| `main.py` | Création de l'application FastAPI et définition des routes |
| `database.py` | Configuration de la connexion et des sessions de base de données |
| `models.py` | Modèles de données persistés |
| `logging_config.py` | Configuration des journaux structurés |
| `tracing.py` | Configuration de l'instrumentation OpenTelemetry |
| `test_main.py` | Tests automatisés de l'API |

Cette organisation évite de concentrer toutes les responsabilités dans un seul module et facilite les évolutions.

### 4.2 Opérations CRUD

Les opérations CRUD correspondent à Create, Read, Update et Delete.

- **Create :** la route POST reçoit les données d'une tâche, les valide et demande leur insertion en base.
- **Read :** les routes GET récupèrent la liste ou une tâche déterminée.
- **Update :** la route PUT modifie une tâche existante.
- **Delete :** la route DELETE supprime une tâche à partir de son identifiant.

Les méthodes HTTP et les codes de réponse rendent le contrat de l'API explicite.

### 4.3 Validation des données

Pydantic intervient dans la validation des données entrantes. Les contrôles ajoutés comprennent notamment :

- titre non vide et limité à 255 caractères ;
- rejet des octets nuls ;
- identifiant positif dans la plage des entiers signés sur 32 bits ;
- réponse 404 lorsqu'une tâche demandée n'existe pas ;
- rejet des données invalides par une réponse HTTP 422.

Ces validations empêchent de transmettre des valeurs incompatibles avec le modèle de données et réduisent les comportements inattendus.

### 4.4 Persistance PostgreSQL

La table de tâches conserve les informations métier dans la base relationnelle. L'API ne dépend donc plus d'un dictionnaire Python global pour conserver les tâches.

Cette évolution est essentielle dans une architecture répliquée : la mémoire d'un processus n'est pas partagée entre les conteneurs. Avec PostgreSQL, plusieurs instances API accèdent à une source de données commune.

## 5. Gestion du code et organisation du projet

### 5.1 Git et GitHub

Le code source est hébergé dans le dépôt :

[https://github.com/zgarnirawen/devops-task-api](https://github.com/zgarnirawen/devops-task-api)

Git conserve l'historique des changements. Les branches isolent les travaux, tandis que les Pull Requests permettent de présenter une évolution, d'en expliquer le contenu et d'examiner ses validations avant intégration.

### 5.2 GitHub Issues

Les Issues ont été utilisées pour décomposer le projet en tâches identifiables. Une issue décrit un objectif, un périmètre et, selon le cas, des critères d'acceptation. Cette organisation facilite le suivi du travail et permet de relier une modification à un besoin.

Les sujets suivis incluent l'API, les tests, Docker, la CI, SAST, la publication d'image, Kubernetes, DAST, monitoring, logs, tracing, documentation et déploiement cloud.

### 5.3 GitHub Projects

GitHub Projects fournit une vue consolidée du travail. Il permet de suivre les éléments associés au dépôt et de visualiser leur avancement. Les issues servent à décrire les unités de travail ; le projet sert à les organiser et à suivre leur état global.

### 5.4 Pull Requests et revue

Les Pull Requests documentent les changements apportés. Les descriptions comprennent des résumés, des listes de modifications, des validations et des références aux issues concernées. La mention `Closes #...` permet de relier la fusion d'une PR à la fermeture de l'issue correspondante.

La PR #19 a notamment constitué un point important de revue autour de l'architecture Kubernetes. Deux risques conceptuels ont été identifiés :

1. un état métier conservé dans la mémoire du processus ne serait pas partagé entre plusieurs pods ;
2. le tag Docker `latest` ne permet pas d'identifier de manière immuable l'image utilisée.

La réponse technique a consisté à externaliser les données dans PostgreSQL et à utiliser des tags d'image associés au SHA du commit pour identifier précisément les versions.

### 5.5 Historique représentatif

| Sujet | Issue | Pull Request |
|---|---:|---:|
| API CRUD et health check | [#1](https://github.com/zgarnirawen/devops-task-api/issues/1) | [#13](https://github.com/zgarnirawen/devops-task-api/pull/13) |
| Tests automatisés | [#2](https://github.com/zgarnirawen/devops-task-api/issues/2) | Travaux initiaux et CI |
| Dockerfile et Compose | [#3](https://github.com/zgarnirawen/devops-task-api/issues/3) | Travaux de conteneurisation |
| CI build/test | [#4](https://github.com/zgarnirawen/devops-task-api/issues/4) | [#16](https://github.com/zgarnirawen/devops-task-api/pull/16) |
| SAST | [#5](https://github.com/zgarnirawen/devops-task-api/issues/5) | [#17](https://github.com/zgarnirawen/devops-task-api/pull/17) |
| Publication Docker Hub | [#6](https://github.com/zgarnirawen/devops-task-api/issues/6) | [#18](https://github.com/zgarnirawen/devops-task-api/pull/18) |
| Kubernetes | [#7](https://github.com/zgarnirawen/devops-task-api/issues/7) | [#19](https://github.com/zgarnirawen/devops-task-api/pull/19), [#24](https://github.com/zgarnirawen/devops-task-api/pull/24) |
| DAST | [#8](https://github.com/zgarnirawen/devops-task-api/issues/8) | [#23](https://github.com/zgarnirawen/devops-task-api/pull/23) |
| Prometheus/Grafana | [#9](https://github.com/zgarnirawen/devops-task-api/issues/9) | [#27](https://github.com/zgarnirawen/devops-task-api/pull/27) |
| Logs JSON | [#10](https://github.com/zgarnirawen/devops-task-api/issues/10) | [#28](https://github.com/zgarnirawen/devops-task-api/pull/28) |
| OpenTelemetry/Jaeger | [#11](https://github.com/zgarnirawen/devops-task-api/issues/11) | [#29](https://github.com/zgarnirawen/devops-task-api/pull/29) |
| Persistance PostgreSQL | [#20](https://github.com/zgarnirawen/devops-task-api/issues/20) | [#22](https://github.com/zgarnirawen/devops-task-api/pull/22) |
| Déploiement EC2 | [#26](https://github.com/zgarnirawen/devops-task-api/issues/26) | [#31](https://github.com/zgarnirawen/devops-task-api/pull/31), [#32](https://github.com/zgarnirawen/devops-task-api/pull/32) |
| Tunnels SSM de monitoring | Suivi dans le projet | [#33](https://github.com/zgarnirawen/devops-task-api/pull/33) |
| Documentation | [#12](https://github.com/zgarnirawen/devops-task-api/issues/12) | [#30](https://github.com/zgarnirawen/devops-task-api/pull/30) |

Les numéros des issues sont les identifiants GitHub réels. Certains titres incluent également un numéro d'ordre de travail qui ne correspond pas nécessairement à l'identifiant de l'issue.

## 6. Conteneurisation et persistance avec Docker

### 6.1 Dockerfile

Le Dockerfile construit une image basée sur Python 3.13 slim. L'objectif est de limiter les dépendances système inutiles et de fournir un environnement d'exécution reproductible.

Le serveur Uvicorn est exécuté avec un utilisateur non privilégié nommé `appuser`. Ce choix applique le principe du moindre privilège au processus applicatif.

### 6.2 Docker Compose

Docker Compose définit les services de l'environnement :

- API FastAPI ;
- PostgreSQL ;
- Prometheus ;
- Grafana ;
- Jaeger.

Les services communiquent sur le réseau Docker au moyen de leurs noms de service. L'API utilise le nom interne du service de base de données et non l'adresse localhost de la machine hôte.

### 6.3 Volumes

Les données PostgreSQL sont conservées dans un volume Docker nommé. Le répertoire de données du conteneur est `/var/lib/postgresql/data`.

Un volume nommé a un cycle de vie distinct de celui du conteneur. Ainsi, remplacer ou redémarrer le conteneur PostgreSQL ne supprime pas automatiquement les données du volume. En revanche, la suppression explicite du volume, une défaillance du stockage ou la perte de l'hôte nécessitent une stratégie de sauvegarde et de restauration.

### 6.4 Ports

Dans l'environnement EC2 observé, les interfaces des services utilisaient les ports hôtes suivants :

| Service | Port hôte | Port interne |
|---|---:|---:|
| API | 8000 | 8000 |
| Grafana | 3301 | 3000 |
| Prometheus | 9091 | 9090 |
| Jaeger UI | 16686 | 16686 |
| PostgreSQL | Non publié directement | 5432 |

L'absence de publication du port PostgreSQL sur l'hôte réduit son exposition réseau directe.

## 7. Intégration continue et publication d'images

### 7.1 Objectif

L'intégration continue automatise la validation des modifications. Elle permet de détecter plus rapidement les erreurs fonctionnelles, les problèmes de sécurité et les difficultés de construction de l'image.

Le workflow se trouve dans `.github/workflows/ci.yml`.

### 7.2 Job build-test

Le job prépare Python 3.13, démarre un service PostgreSQL, installe les dépendances de développement et exécute pytest. Il vérifie également que l'image Docker peut être construite.

Les tests couvrent les principales routes, la validation, les réponses HTTP et les comportements de journalisation. Le nombre de tests évolue avec le dépôt ; les résultats doivent être associés à une exécution ou un commit précis plutôt que présentés comme un nombre immuable.

### 7.3 Job SAST

Le SAST (Static Application Security Testing) analyse le code sans exécuter l'application.

- **Bandit** recherche des motifs de code Python susceptibles de présenter des risques.
- **pip-audit** compare les dépendances Python aux avis de vulnérabilité connus.

Les rapports sont conservés comme artefacts GitHub Actions. Un résultat sans anomalie détectée signifie qu'aucun problème n'a été signalé par ces outils dans le périmètre et à la date de l'analyse ; cela ne constitue pas une preuve d'absence absolue de vulnérabilité.

### 7.4 Job DAST

Le DAST (Dynamic Application Security Testing) analyse une application en fonctionnement. Le job démarre l'API et PostgreSQL, attend que les endpoints de santé et de données soient disponibles, puis exécute OWASP ZAP sur le document OpenAPI.

Le rapport HTML est téléversé comme artefact. L'environnement de test est arrêté à la fin du job, y compris en cas d'échec.

Un résultat rapporté lors du projet était de 120 éléments passés, zéro échec et zéro avertissement. Ce résultat correspond à l'exécution concernée et ne garantit pas l'absence de toutes les vulnérabilités.

### 7.5 Job de publication

Le job `publish` dépend de la réussite des validations précédentes. Lors d'un push sur `main`, il publie l'image sur Docker Hub avec deux tags :

- `latest`, tag pratique mais mutable ;
- le SHA complet du commit, tag permettant d'identifier précisément la version du code.

Les secrets `DOCKERHUB_USERNAME` et `DOCKERHUB_TOKEN` sont utilisés pour l'authentification au registre. Ils ne doivent pas être inscrits dans le dépôt.

### 7.6 Différence entre CI et déploiement

La construction et la publication d'une image ne signifient pas que l'application distante a été mise à jour. Le déploiement est une étape distincte du workflow. Le dépôt contient désormais un job séparé qui effectue cette étape via AWS Systems Manager.

## 8. Sécurité applicative et analyse des vulnérabilités

### 8.1 Validation et en-têtes HTTP

Le renforcement applicatif comprend notamment :

- `X-Content-Type-Options: nosniff` ;
- `Cross-Origin-Resource-Policy: same-origin` ;
- validation de la longueur du titre ;
- rejet des caractères NUL ;
- restriction des identifiants à la plage des entiers signés sur 32 bits.

Ces protections réduisent certains risques liés aux entrées invalides et au traitement des réponses HTTP.

### 8.2 Dépendances

L'audit des dépendances est important car une application peut être exposée par une bibliothèque tierce même si son code propre ne contient pas de vulnérabilité évidente. pip-audit complète donc l'analyse statique du code.

### 8.3 Conteneurs et secrets

L'API s'exécute avec un utilisateur non privilégié. Les secrets Docker Hub et AWS sont fournis via GitHub Actions Secrets. Les paramètres de base de données sont fournis par configuration d'environnement ou Secret Kubernetes.

Les secrets Kubernetes sont un mécanisme de distribution de valeurs sensibles, mais ils ne remplacent pas à eux seuls le chiffrement au repos, les politiques RBAC, la rotation et une gestion centralisée des secrets.

### 8.4 Réseau et accès distant

L'accès aux interfaces de monitoring EC2 peut être effectué par port forwarding SSM. Cette approche permet de consulter Prometheus, Grafana et Jaeger à travers des ports locaux sans devoir rendre ces interfaces accessibles publiquement.

Après validation des tunnels, les règles entrantes publiques des ports de monitoring doivent être retirées. L'API publique et les accès d'administration doivent également être protégés selon le besoin réel.

## 9. Orchestration Kubernetes avec kind

### 9.1 Objectif

kind permet de créer un cluster Kubernetes local pour apprendre et tester les ressources d'orchestration sans nécessiter un cluster cloud géré.

Le cluster utilisé dans ce projet comporte un seul nœud. Il s'agit d'un environnement de validation local et non d'une preuve de haute disponibilité multi-nœuds.

### 9.2 API Deployment

Le Deployment définit deux réplicas API. Kubernetes cherche à maintenir le nombre souhaité de pods et peut recréer un pod en cas de suppression ou d'échec.

La réplication n'est correcte que si les instances partagent l'état métier. Le stockage PostgreSQL partagé répond à cette exigence : les tâches ne sont pas conservées uniquement dans la mémoire de chaque pod.

### 9.3 Probes

La readiness probe vérifie si un pod peut recevoir du trafic. Si le contrôle échoue, le pod peut être retiré temporairement des endpoints du Service.

La liveness probe détecte un conteneur qui ne fonctionne plus correctement et peut entraîner son redémarrage.

Les deux mécanismes utilisent l'endpoint `/health`, mais leur rôle opérationnel est différent.

### 9.4 Ressources et exposition

Des requests et limits encadrent la consommation CPU et mémoire de l'API. Le Service de type NodePort utilise le port 30080. Dans la configuration kind, ce port a été rendu accessible depuis l'hôte au travers du port 8081.

### 9.5 PostgreSQL StatefulSet

PostgreSQL est déployé avec un StatefulSet et un stockage persistant. Un Service ClusterIP fournit une adresse interne stable. Les informations de connexion sont fournies par un Secret nommé `postgres-secret`.

Cette séparation distingue les pods applicatifs réplicables de la base de données qui conserve l'état métier.

### 9.6 Vérifications rapportées

Les vérifications effectuées ont notamment porté sur la présence de deux pods API Running, la réponse de `/health`, l'accès via le port hôte 8081 et la conservation des données après remplacement d'un pod API. Le cluster reste toutefois un cluster local à un seul nœud.

## 10. Observabilité : métriques, journaux et traces

### 10.1 Pourquoi l'observabilité ?

Un endpoint qui répond ne suffit pas à comprendre le comportement d'une application. Il faut pouvoir suivre les volumes de requêtes, les latences, les erreurs et les opérations internes afin de diagnostiquer les problèmes.

Le projet combine trois signaux complémentaires : métriques, logs et traces.

### 10.2 Prometheus

L'application expose les métriques HTTP sur `/metrics` avec `prometheus-fastapi-instrumentator`. Prometheus collecte ces métriques selon une fréquence de cinq secondes configurée dans le fichier de scrape.

La cible API a été observée en état UP lors des vérifications. Cela signifie que Prometheus parvenait à joindre l'endpoint de métriques à ce moment-là.

### 10.3 Grafana

Grafana utilise Prometheus comme source de données. Le tableau de bord provisionné comprend :

1. débit des requêtes HTTP ;
2. répartition par code de statut ;
3. latence p95 ;
4. nombre de requêtes par endpoint.

Le p95 est le 95e percentile de la distribution des durées mesurées : environ 95 % des observations se situent sous cette valeur dans la population et la fenêtre étudiées.

Une valeur p95 proche de 95 ms a été observée lors d'une vérification. Cette valeur est un résultat ponctuel, dépendant du trafic, de la fenêtre et de l'environnement.

### 10.4 Journaux JSON

Le module de journalisation produit des événements structurés comprenant notamment :

- timestamp UTC ;
- niveau de journalisation ;
- méthode HTTP ;
- chemin ;
- statut HTTP ;
- durée de traitement ;
- identifiant de requête ;
- détails d'exception lorsqu'ils sont disponibles.

L'identifiant de requête est retourné au client via `X-Request-ID`. Il facilite la corrélation entre une réponse HTTP et les logs correspondants.

### 10.5 OpenTelemetry et Jaeger

OpenTelemetry instrumente les requêtes FastAPI et les opérations SQLAlchemy. Les traces sont exportées à Jaeger au moyen d'OTLP gRPC.

Les vérifications rapportées ont permis d'observer des spans HTTP ainsi que des spans associés aux connexions et opérations SQL PostgreSQL, notamment des requêtes SELECT.

### 10.6 Interprétation des mesures

Les latences affichées dans Grafana et les durées de traces Jaeger ne sont pas nécessairement identiques. Prometheus présente des statistiques agrégées sur une fenêtre et une population de mesures ; Jaeger présente les traces individuelles effectivement enregistrées, éventuellement échantillonnées.

Une comparaison correcte doit prendre en compte la fenêtre temporelle, le nombre de requêtes, l'échantillonnage et la nature exacte de la mesure. Une différence entre les deux outils n'indique donc pas automatiquement une erreur.

## 11. Déploiement cloud sur AWS EC2

### 11.1 Environnement

Le projet a utilisé une instance EC2 dans AWS Academy Learner Lab. L'environnement observé était Ubuntu 24.04, type t3.medium, dans la région us-east-1.

AWS Academy fournit un environnement pédagogique dont les ressources et les identifiants temporaires dépendent de la session du laboratoire. Il ne faut pas assimiler cette expérience à un compte cloud de production permanent.

### 11.2 Services exécutés

Docker Compose a été utilisé pour exécuter les cinq composants principaux :

- API ;
- PostgreSQL ;
- Grafana ;
- Prometheus ;
- Jaeger.

L'endpoint de santé de l'API a retourné `{"status":"ok"}` durant la validation documentée. Les cinq conteneurs ont été observés en fonctionnement et PostgreSQL disposait d'un health check satisfaisant.

### 11.3 Administration avec Systems Manager

AWS Systems Manager a permis d'exécuter des commandes sur l'instance distante. Certaines commandes Docker ont nécessité `sudo`, car l'utilisateur de la session ne disposait pas directement des permissions sur le socket Docker.

Exemples de commandes d'inspection utilisées :

```bash
sudo docker ps
sudo docker logs --tail 20 <api-container>
```

Les logs du conteneur ont permis de vérifier les requêtes HTTP et les événements de journalisation JSON.

### 11.4 Limites du laboratoire

Les identifiants AWS Academy sont temporaires et expirent à la fin de leur période de validité. Le déploiement automatisé via GitHub Actions dépend donc de la présence de valeurs à jour dans les secrets du dépôt et de l'état opérationnel de l'instance.

Lorsque le laboratoire est arrêté, l'instance et ses ressources peuvent devenir indisponibles. L'adresse publique et la disponibilité du service ne doivent pas être considérées comme permanentes.

## 12. Déploiement automatisé, vérification et rollback

### 12.1 Principe

Un job `deploy` a été ajouté au workflow après la publication Docker. Il est conditionné à un push sur `main` et dépend de la réussite du job `publish`.

L'authentification AWS utilise les secrets temporaires suivants :

- `AWS_ACCESS_KEY_ID` ;
- `AWS_SECRET_ACCESS_KEY` ;
- `AWS_SESSION_TOKEN`.

Le workflow configure les identifiants AWS, puis invoque AWS Systems Manager Run Command sur l'instance EC2.

### 12.2 Déploiement par SHA

Le job déploie l'image identifiée par le SHA complet du commit. Cela évite de déployer une version indéterminée correspondant à un tag mutable.

Sur l'instance, le script :

1. se place dans le répertoire du projet ;
2. identifie le conteneur API courant ;
3. récupère la référence de l'image précédemment utilisée ;
4. vérifie que cette image précédente est disponible localement ;
5. écrit un fichier Compose override temporaire avec la nouvelle image ;
6. télécharge la nouvelle image ;
7. recrée uniquement le service API.

PostgreSQL, Prometheus, Grafana, Jaeger, le fichier `.env` et les volumes nommés ne sont pas volontairement recréés par cette opération.

### 12.3 Vérification de santé

Après le redémarrage de l'API, le workflow interroge `http://127.0.0.1:8000/health` sur l'instance. Le contrôle est répété pendant une durée maximale définie dans le script.

Si l'endpoint répond correctement, le déploiement est déclaré réussi.

### 12.4 Rollback automatique

Si le nouveau conteneur ne démarre pas ou si le contrôle de santé échoue, le script tente de recréer le service API avec l'image précédemment exécutée. Il vérifie ensuite à nouveau l'endpoint de santé.

Ce mécanisme illustre une stratégie de rollback simple basée sur une version connue. Il s'agit d'une tentative de récupération et non d'une garantie absolue : elle dépend de la disponibilité de l'instance, du démon Docker, de SSM et de l'image précédente.

### 12.5 Dépendance aux identifiants temporaires

Le job dépend des identifiants AWS Academy. S'ils expirent, le job ne peut pas s'authentifier. Une automatisation durable demanderait une identité de service et un mécanisme d'authentification adaptés à un environnement cloud permanent, par exemple une fédération OIDC lorsque le compte et les politiques l'autorisent.

Le laboratoire pédagogique impose des contraintes qui ne sont pas nécessairement présentes dans un compte AWS standard.

## 13. Validation de la persistance des données

### 13.1 Objectif

Le test vise à vérifier que les données métier ne dépendent pas du cycle de vie du conteneur PostgreSQL. Il permet de distinguer le redémarrage du processus de base de données de la suppression de son stockage persistant.

### 13.2 Volume Docker

Sur EC2, le volume nommé du projet Compose était associé au répertoire PostgreSQL `/var/lib/postgresql/data`. Le conteneur pouvait donc être redémarré tout en réutilisant le stockage existant.

### 13.3 Scénario exécuté

Le test rapporté a suivi les étapes suivantes :

1. une tâche existante, identifiée par l'ID 2 et intitulée `Persistence test on AWS EC2`, était présente ;
2. le conteneur PostgreSQL a été redémarré ;
3. son état de santé a été vérifié ;
4. la tâche existante a été retrouvée après redémarrage ;
5. une nouvelle tâche intitulée `Persistence verification after PostgreSQL restart` a été créée ;
6. l'API a retourné l'identifiant 4 ;
7. une requête GET a permis de retrouver les tâches concernées ;
8. la séquence PostgreSQL indiquait `last_value = 4` et `is_called = true`.

### 13.4 Interprétation

Ce scénario confirme la persistance à travers le redémarrage du conteneur PostgreSQL dans l'environnement testé et la reprise des opérations d'écriture.

Il ne valide pas les scénarios suivants :

- redémarrage complet de l'instance EC2 ;
- perte ou corruption du volume ;
- restauration depuis une sauvegarde ;
- reprise après sinistre sur un autre hôte.

Une stratégie de sauvegarde/restauration reste nécessaire pour ces situations.

## 14. Difficultés rencontrées et solutions

### 14.1 État en mémoire et réplicas

**Difficulté :** un état stocké dans une variable globale Python est propre au processus. Deux pods ne partagent pas automatiquement cette mémoire.

**Solution :** externaliser les tâches dans PostgreSQL et configurer les instances API pour utiliser la même base.

**Apprentissage :** la réplication de processus n'assure pas la cohérence d'un état métier local.

### 14.2 Tags Docker mutables

**Difficulté :** `latest` peut pointer vers une image différente à deux moments distincts.

**Solution :** publier et déployer également une image identifiée par le SHA du commit.

**Apprentissage :** l'identification immuable facilite la traçabilité, le diagnostic et le rollback.

### 14.3 Dépendances de l'image

L'intégration de modules additionnels a nécessité de vérifier que les fichiers Python et dépendances correspondants étaient bien copiés ou installés dans l'image Docker. L'instrumentation SQLAlchemy a notamment nécessité la dépendance `greenlet`. La reconstruction de l'image et le redémarrage du service ont permis de vérifier l'intégration.

### 14.4 Permissions Docker sur EC2

Les commandes Docker exécutées depuis certaines sessions SSM nécessitaient des privilèges élevés. L'utilisation de `sudo` a permis d'effectuer les opérations d'inspection et de diagnostic.

### 14.5 Identifiants AWS temporaires

L'authentification AWS depuis GitHub Actions dépend de valeurs temporaires fournies par Learner Lab. Ces valeurs expirent et doivent être renouvelées. Cette contrainte a motivé une documentation explicite des secrets nécessaires et des conditions de disponibilité du job.

### 14.6 Mesures d'observabilité différentes

Les statistiques agrégées Prometheus et les durées des traces Jaeger ne mesurent pas exactement la même population. Leur interprétation nécessite de prendre en compte la fenêtre, l'échantillonnage et le type de mesure.

## 15. Limites et perspectives

### 15.1 Sécurité de l'accès HTTP

Une mise en production demanderait un reverse proxy correctement configuré, un nom de domaine, HTTPS/TLS et des règles réseau restrictives. Les interfaces de monitoring ne devraient pas être exposées publiquement sans contrôle d'accès.

### 15.2 Secrets

Les GitHub Secrets et Kubernetes Secrets sont adaptés à la séparation des valeurs sensibles du code. Une infrastructure plus avancée pourrait intégrer un gestionnaire centralisé, la rotation des secrets et des politiques d'accès plus granulaires.

### 15.3 Sauvegarde et restauration

La persistance par volume ne remplace pas les sauvegardes. Il faudrait automatiser des sauvegardes PostgreSQL, les stocker indépendamment de l'instance et tester régulièrement leur restauration.

### 15.4 Haute disponibilité

Le cluster kind utilisé est mono-nœud. Une validation de haute disponibilité demanderait plusieurs nœuds et des tests de perte de nœud, de répartition et de reprise.

### 15.5 Tests de charge et de résilience

Des tests complémentaires pourraient mesurer le comportement sous charge, la saturation des ressources, l'indisponibilité de PostgreSQL et la récupération après redémarrage complet de l'hôte.

### 15.6 Déploiement cloud permanent

AWS Academy est un environnement pédagogique à durée et permissions limitées. Une exploitation permanente demanderait un compte et une infrastructure adaptés, des identités de service durables, des sauvegardes, des alertes et une politique de coûts.

### 15.7 Observabilité opérationnelle

Les métriques, logs et traces sont présents, mais une plateforme de production devrait également définir des alertes, des seuils, des objectifs de service, une rétention des données et des procédures d'intervention.

## 16. Compétences acquises

### Développement backend
- conception d'API REST ;
- FastAPI et Pydantic ;
- gestion de sessions SQLAlchemy ;
- persistance PostgreSQL ;
- validation et gestion des erreurs HTTP.

### DevOps et automatisation
- Dockerfile et Docker Compose ;
- workflows GitHub Actions ;
- dépendances entre jobs ;
- tests automatisés ;
- publication d'images versionnées ;
- secrets de pipeline ;
- déploiement distant via SSM ;
- contrôle de santé et rollback.

### Sécurité
- analyse statique avec Bandit ;
- audit de dépendances avec pip-audit ;
- analyse dynamique avec OWASP ZAP ;
- validation des entrées ;
- réduction des privilèges des conteneurs ;
- gestion des secrets et exposition réseau.

### Cloud Native
- manifestes Kubernetes ;
- Deployment, StatefulSet, Service, Secret ;
- readiness/liveness probes ;
- volumes persistants ;
- réplication de pods ;
- cluster local kind.

### Observabilité
- métriques Prometheus ;
- tableaux de bord Grafana ;
- logs JSON et corrélation par request ID ;
- instrumentation OpenTelemetry ;
- analyse des traces Jaeger.

### Méthodologie
- gestion des tâches par GitHub Issues ;
- planification et suivi par GitHub Projects ;
- branches et Pull Requests ;
- revue de code ;
- documentation des validations et limites.

## 17. Conclusion générale

Ce projet a permis de construire une chaîne DevOps autour d'une API REST, en reliant le développement applicatif à l'intégration continue, à la sécurité, à la conteneurisation, à l'orchestration, au déploiement cloud et à l'observabilité.

L'utilisation de PostgreSQL a permis de corriger la limite d'un état métier conservé en mémoire et de rendre les données communes aux réplicas. Les tests, les analyses Bandit et pip-audit, le scan OWASP ZAP et la publication d'images Docker ont structuré les contrôles du cycle de livraison.

Le projet a également dépassé la simple publication d'image : un job de déploiement EC2 via AWS Systems Manager a été ajouté, avec déploiement par SHA, contrôle de santé et tentative de rollback. La dépendance aux identifiants temporaires AWS Academy reste toutefois une contrainte opérationnelle importante.

Kubernetes avec kind a permis de pratiquer la réplication, les sondes, les services, les secrets et le stockage persistant. Prometheus, Grafana, les journaux JSON et Jaeger ont apporté une vision complémentaire du comportement de l'application. Enfin, le suivi par Issues, Pull Requests et GitHub Projects a assuré la traçabilité de l'évolution technique.

L'expérience montre qu'une démarche DevOps ne consiste pas uniquement à automatiser des commandes. Elle nécessite de comprendre les dépendances entre composants, de maîtriser la persistance, d'identifier les risques, de définir des contrôles de validation et de documenter honnêtement les limites de l'environnement.

## 18. Annexes et références

### A. Ressources

- Dépôt GitHub : [zgarnirawen/devops-task-api](https://github.com/zgarnirawen/devops-task-api)
- Workflow CI : [GitHub Actions](https://github.com/zgarnirawen/devops-task-api/actions)
- Image Docker Hub : [zgarnirawani/task-api](https://hub.docker.com/r/zgarnirawani/task-api)
- Issues : [GitHub Issues](https://github.com/zgarnirawen/devops-task-api/issues)
- Pull Requests : [GitHub Pull Requests](https://github.com/zgarnirawen/devops-task-api/pulls)

### B. Principales vérifications rapportées

| Élément | Résultat documenté |
|---|---|
| API EC2 | `/health` a retourné `status: ok` lors de la validation |
| Services EC2 | API, PostgreSQL, Grafana, Prometheus et Jaeger observés en fonctionnement |
| PostgreSQL | Redémarrage du conteneur validé |
| Persistance | Tâche existante retrouvée et nouvelle tâche créée après le redémarrage |
| Kubernetes | Deux pods API Running observés dans le cluster kind mono-nœud |
| NodePort | Accès via le port hôte 8081 dans la configuration kind |
| Prometheus | Cible observée UP |
| Grafana | Dashboard provisionné |
| Jaeger | Traces HTTP et spans SQL observés |
| OWASP ZAP | Exécution rapportée : 120 éléments passés, 0 échec, 0 avertissement |
| CI | Jobs de tests, SAST, DAST, publication et déploiement décrits dans le workflow |

Ces résultats sont des observations rapportées au moment des tests et ne doivent pas être interprétés comme des contrôles exécutés en continu après la fin du laboratoire.

### C. Précisions importantes

- Le cluster kind utilisé comporte un seul nœud.
- Le test PostgreSQL valide un redémarrage du conteneur et non une restauration après perte de l'hôte.
- Les identifiants AWS Academy sont temporaires et expirent.
- Le job EC2 dépend de la disponibilité de l'instance et de Systems Manager.
- Le rollback est une tentative automatique conditionnée à la disponibilité de l'image précédente et de l'infrastructure.
- Les outils de sécurité ne garantissent pas l'absence de toute vulnérabilité.
- Les volumes persistants ne remplacent pas une stratégie de sauvegarde.

### D. Traçabilité du travail

Le travail est suivi par les issues et PR listées dans la section 5. Les liens permettent de consulter les objectifs, les changements, les validations et les décisions techniques directement dans GitHub.
