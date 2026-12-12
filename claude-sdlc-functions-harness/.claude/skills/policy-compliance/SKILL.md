---
name: policy-compliance
description: Organization compliance and data policy (personal data, retention, data residency, audit trail, change management) for Azure Functions work. Apply when a spec, plan or change stores, moves, logs or exports data, adds a region, or changes how changes are approved.
user-invocable: false
---
Compliance policy (owner: Data governance / Compliance; replace with your organization's
policy). A conflict is a concern for the owner, recorded in the spec before build.

1. Classify data the change touches: public, internal, confidential, personal. Personal data
   needs a stated purpose, minimisation, and the owner's sign-off.
2. Data residency: data stays in the regions listed for the environment in
   azure-environments.json. A new region or a cross-region copy is a concern.
3. Retention: logs and telemetry follow the workspace retention set by the platform team; no
   extra copies of personal data in blobs, queues or dead-letter queues without a retention plan.
4. Audit: every production change traces to an approved change (intent/spec/plan), a reviewed
   PR and a pipeline run. No manual production changes; break-glass is a human process.
5. Separation of duties: the author (human or agent) does not approve their own change; an
   agent never approves.
6. Third-party services and new data flows out of the tenant need the owner's approval.
