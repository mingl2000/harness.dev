## What and why
<!-- One or two sentences. Link the issue, spec or feature id (F-00x). -->

## How it was verified
<!-- Commands you ran and what they showed. "Tests pass" alone is not enough. -->

## Checklist
- [ ] `./build.ps1 check` passes locally
- [ ] New behaviour has tests (xUnit or Pester)
- [ ] Infra changes: what-if attached (`./scripts/Invoke-BicepWhatIf.ps1`), no production deploy from a workstation
- [ ] Reviewed by a human (Claude review is advisory)
