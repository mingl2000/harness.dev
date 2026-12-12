---
name: policy-api-design
description: Organization API design guidelines for HTTP-triggered Azure Functions (routes, verbs, status codes, ProblemDetails errors, pagination, versioning, compatibility). Apply when a spec or change adds or changes an HTTP endpoint or a message contract.
user-invocable: false
---
API design guidelines (owner: API guild; replace with yours). This is the "UX" of an API.

1. Routes: `api/<plural-resource>[/{id}[/<sub-resource>]]`, lowercase, no verbs in paths.
2. Verbs: GET reads (safe), POST creates (201 + Location), PUT replaces, PATCH updates,
   DELETE removes (204). Idempotent where the verb says so.
3. Errors: RFC 9457 ProblemDetails with status, title, detail; 400 validation, 401/403 auth,
   404 unknown id, 409 conflict, 415 wrong media type, 429 throttled; never 500 for bad input.
4. Collections: paginate past 100 items (`?top=&continuationToken=`), stable ordering.
5. Compatibility: additive changes only within a version; removing or renaming fields or
   changing types is breaking and needs a new route version and a deprecation plan.
6. Messages (Service Bus, Storage queues, Event Grid): versioned schema, idempotent consumers
   (dedupe by message id), poison/dead-letter handling described in the spec.
7. Time in UTC ISO 8601; ids opaque to callers.
