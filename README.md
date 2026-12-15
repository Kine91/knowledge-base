# Senior Engineering Knowledge Base

Techniczne kompendium dla Senior Full-Stack Engineer: mechanizmy, granice, failure modes, trade-offs i przykłady. Bez pytań rekrutacyjnych.

## Start lokalnie

```bash
git clone https://github.com/Kine91/knowledge-base.git
cd knowledge-base
# wyszukiwanie pełnotekstowe wymaga wygenerowanego indeksu i HTTP:
python3 scripts/build-search-index.py
python3 -m http.server 8000
```

Strony działają lokalnie bez bundlera. GitHub pokazuje źródło HTML, nie renderuje strony.

## Rozdziały

### Cloud

- [AWS — architektura](aws.html) — Dobór usług, koszty, IaC, availability
- [Lambda](lambda.html) — Lifecycle, cold/warm, concurrency, limits
- [API Gateway](api-gateway.html) — Ingress, quotas, JWT, timeout
- [ECS / Fargate / EC2](compute.html) — Task lifecycle, deployment, autoscaling
- [SQS / SNS / EventBridge](messaging.html) — Delivery, batching, retry, outbox, Step Functions
- [S3](s3.html) — Consistency, multipart, security, events
- [IAM / VPC / RDS](aws-security.html) — Policies, STS, routing, secrets, failover

### Backend

- [Node.js / runtime](node-typescript.html) — Event loop, libuv, streams, GC, NestJS
- [Backend API](backend-api.html) — HTTP, gRPC, WebSocket, auth, idempotency
- [PostgreSQL](postgres.html) — MVCC, WAL, isolation, locks, tuning, pooling
- [PostgreSQL performance & design](postgres-performance.html) — Monitoring, EXPLAIN, SQL/ORM, schemat, tuning, partycjonowanie i migracje
- [Database indexes](database-indexes.html) — B-tree, GIN, BRIN, query planner, DynamoDB PK/SK, GSI/LSI, projections i koszty
- [Concurrency control](concurrency.html) — Rezerwacje miejsc, atomic writes, optimistic/pessimistic locking, SQL, DynamoDB, sharding i kolejki
- [NoSQL — MongoDB i Amazon DocumentDB](nosql.html) — Modelowanie dokumentów, aggregation, indeksy, replication, sharding, transakcje, Node.js i kompatybilność AWS
- [DynamoDB / Redis / Kafka](data-messaging.html) — Partitioning, cache, offsets, delivery
- [SAP integration](sap.html) — Protocols, consistency, reconciliation, mapping

### Frontend

- [React / frontend](react.html) — React 19.3, diagramy, hooki, layout, Zustand, Redux Toolkit i performance
- [Next.js / App Router](nextjs.html) — RSC, SSR, PPR, cache, real-time, BFF, security i deployment

### General

- [Mikroserwisy / system design](architecture.html) — Consistency, saga, capacity, resilience, CQRS
- [Clean Code / Design Patterns](patterns.html) — SOLID, DDD, architecture, review
- [TypeScript](typescript.html) — Variance, generics, conditional types, modules
- [Testowanie](testing.html) — Integration, contract, E2E, concurrency, performance
- [Observability / SRE](operations.html) — SLO, tracing, diagnostics, incident runbooks
- [Case study: system zamówień](interview.html) — Referencyjny system end-to-end i awarie

## Standard rozbudowy

- Mechanika, konsekwencje, edge cases, scenariusze awarii, diagnostyka, trade-offs.
- Przykłady kodu z jawnymi założeniami; nie wszystkie są gotowymi programami.
- Limity AWS weryfikuj w aktualnych docs i Service Quotas dla konta/Regionu.
- Jeden wspólny stylesheet, nawigacja i spis treści. Bez quizów i podstawowych definicji.
- Plik interview.html zachowuje adres historyczny; zawiera techniczny case study.

## Deployment online

[Terraform + GitHub Actions + S3 + CloudFront — konfiguracja i bootstrap](terraform/README.md). Każdy push do main lub develop uruchamia publikację statycznych plików po jednorazowej konfiguracji AWS i zmiennych GitHub. Oba branche publikują do tego samego środowiska; ostatni udany deployment wygrywa. CloudFront, OAC i polityka bucketa są zarządzane przez jednorazowy bootstrap. Kolejne deploymenty aktualizują tylko treść S3.

## Nawigacja i wyszukiwanie

Cztery kategorie: Cloud, Backend, Frontend, General. Menu mobilne i wyszukiwanie działają w przeglądarce. `site.js` pobiera `search-index.json` dopiero przy pierwszym zapytaniu; indeks zawiera tekst rozdziałów, nagłówki i przykłady kodu, linki prowadzą do odpowiednich sekcji. `Ctrl/Cmd+K` otwiera wyszukiwarkę. Można ograniczyć wyniki do jednej kategorii. Wyszukiwanie ignoruje wielkość liter i polskie znaki diakrytyczne, nie jest wyszukiwaniem semantycznym/AI ani korektą literówek.

Indeks jest generowany automatycznie w GitHub Actions przed Terraform plan. Lokalnie uruchom generator ponownie po zmianach. Każdy nowy rozdział w root wymaga `<meta name="kb-category" content="Cloud">` (właściwa nazwa jednej z czterech kategorii), nagłówka h1 w main oraz dodania go do statycznej nawigacji i spisu treści. Stabilne ID nagłówków poprawiają precyzję wyników. Bez JavaScript rozdziały i grupy są dostępne, a na małym ekranie menu pozostaje rozwinięte. Przy otwieraniu bezpośrednio przez file:// wyszukiwanie może nie działać; użyj lokalnego HTTP.
