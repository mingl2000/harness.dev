---
name: policy-security
description: Organization security policy for Azure Functions code and infra (auth levels, identity, secrets, input handling, logging of sensitive data, dependencies). Apply when writing or reviewing a spec, plan or code that adds endpoints, triggers, settings, identities or data flows.
user-invocable: false
---
Security policy (owner: AppSec; replace with your organization's policy and owner). Each rule is
a check; a spec or diff that breaks one is an Important finding / open concern for AppSec.

1. HTTP triggers use `AuthorizationLevel.Function` or stronger (Entra ID via App Service
   authentication). `Anonymous` only for health/probe routes that return no data.
2. No secrets in code, appsettings, Bicep or parameters. Azure access with managed identity;
   other secrets as Key Vault references. Connection strings with keys are a concern.
3. Validate every input at the adapter: type, range, length, format. Reject with 400
   ProblemDetails; never echo raw input into errors or logs.
4. Never log tokens, keys, connection strings, request bodies or personal data. Log ids.
5. Outbound calls: HTTPS only, timeouts set, no TLS validation bypass.
6. New NuGet packages: from nuget.org, maintained, no known vulnerabilities
   (`dotnet list package --vulnerable`), added via `dotnet add`.
7. Storage, Service Bus, Key Vault: public network access and shared keys off where the
   platform team supports it; least-privilege roles requested from the RBAC owners.
8. Anything touching authentication, authorization or cryptography needs AppSec sign-off in the
   spec's Policy review table.
