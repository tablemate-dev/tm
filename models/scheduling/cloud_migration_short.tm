# We are migrating eleven services to the new cloud account: Network, IAM, Database, Cache, Queue, AuthSvc, Billing, API, Frontend, Monitoring and DNS. Each service moves in one maintenance window; windows are numbered from 1.
#
# 1. We have four maintenance windows.
# 2. The ops team can migrate at most three services per window.
# 3. Network and IAM go first: no other service can move until both of them have.
# 4. The database must be migrated before the cache, the queue and the billing service.
# 5. The API depends on AuthSvc, the database and the queue.
# 6. The frontend can only switch once the API has moved.
# 7. DNS switches over together with the frontend.
# 8. Monitoring must not move in the same window as the database, nor in the same window as the API.
# 9. Billing can't wait past window 3.
#
# Goal: Get the frontend moved as early as possible.

GLOBAL Services = (Network, IAM, Database, Cache, Queue, AuthSvc, Billing, API, Frontend, Monitoring, DNS)
GLOBAL window_count = 4
GLOBAL max_services = 3
GLOBAL billing_deadline = 3

TABLE services
    KNOWN   Service   IN Services
    UNKNOWN Window    IN 1..11

CONSTRAINT four_windows
    FOREACH s IN services
    MUSTBE s.Window <= window_count

CONSTRAINT max_three_per_window
    FOREACH window IN DOMAIN(services.Window)
    MUSTBE COUNT(services[Window = window]) <= max_services

CONSTRAINT network_and_iam_first
    FOREACH first IN services[Service IN (Network, IAM)],
            other IN services[Service NOT IN (Network, IAM)]
    MUSTBE first.Window < other.Window

CONSTRAINT database_before_its_users
    FOREACH s IN services[Service IN (Cache, Queue, Billing)]
    MUSTBE services[Service = Database].Window < s.Window

CONSTRAINT api_after_its_needs
    FOREACH s IN services[Service IN (AuthSvc, Database, Queue)]
    MUSTBE s.Window < services[Service = API].Window

CONSTRAINT frontend_after_api
    MUSTBE services[Service = API].Window < services[Service = Frontend].Window

CONSTRAINT dns_with_frontend
    MUSTBE services[Service = DNS].Window = services[Service = Frontend].Window

CONSTRAINT monitoring_apart_from_database_and_api
    FOREACH s IN services[Service IN (Database, API)]
    MUSTBE services[Service = Monitoring].Window <> s.Window

CONSTRAINT billing_by_window_3
    MUSTBE services[Service = Billing].Window <= billing_deadline

OBJECTIVE earliest_frontend
    MINIMIZE services[Service = Frontend].Window
