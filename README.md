# Telehealth-Flow-Manager

Virtual clinic scheduling, intake forms, symptom triage, and e‑prescriptions.

This repository contains two independent Clarity smart contracts that model core telehealth workflows without external dependencies, cross-contract calls, or traits. The design favors simple, verifiable state transitions and least-privilege authorization suited to on‑chain auditability.

## Contracts

- patient-journey
  - Pre‑visit intake capture (demographics, complaints, vitals snapshot, free‑text)
  - Consent management (care, HIPAA-like authorization) with explicit revoke/renew
  - Insurance card capture (payer code, policy number, group, member ID, expiration)
  - Triage routing labels (self‑declared or clinician‑assigned)
  - Read‑only getters for safe UI consumption
- care-delivery
  - Appointment/visit lifecycle (request → confirm → complete/cancel)
  - SOAP notes (Subjective, Objective, Assessment, Plan) stored as separate fields
  - eRx (simple prescription record: drug, dose, qty, refills, directions)
  - Lab orders (order ID, test code, priority, status updates)
  - Follow‑up reminders (due block height and message)

Each contract is fully self‑contained and makes no cross‑contract calls.

## Roles and authorization

- Contract deployer is an admin; additional admins can be added/removed by an admin.
- patient-journey:
  - Patients manage their own intake/consent/insurance.
  - Optional clinician role can set triage labels.
- care-delivery:
  - Patients request/cancel visits and can view their records.
  - Clinicians confirm/complete visits, write SOAP, eRx, and labs.

All state changes are enforced by require! checks and explicit role maps.

## Data model highlights

- Maps keyed by principal or composite keys to avoid unbounded iteration.
- Enumerations represented as uint constants.
- Events emitted via print for critical transitions (usable by indexers).

## Development

Prerequisites: Clarinet and Node.js.

Common tasks:

- Check all contracts
  - `clarinet check`
- Add a new contract scaffold
  - `clarinet contract new <name>`
- Format with Clarinet formatter (if installed)
  - `clarinet format` (optional)

Project structure:

- `contracts/` Clarity source files (`*.clar`)
- `tests/` JavaScript/TypeScript tests (scaffolded)
- `Clarinet.toml` Project configuration
- `package.json` Dev tooling metadata

## Safety and limitations

- No cross‑contract calls or trait usage by design.
- No PII storage beyond minimal structured fields for demo purposes.
- Intended as a reference implementation; adapt auth and fields to your compliance needs.

## License

MIT