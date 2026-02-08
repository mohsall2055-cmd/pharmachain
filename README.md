PharmaChain is a Clarity smart contract that helps prevent counterfeit medicine by recording provenance and custody changes of drug batches on-chain.

It models a minimal supply chain:
- Regulator (admin) initializes the contract and manages role whitelists.
- Manufacturers register batches of drugs.
- Distributors and Pharmacies receive and transfer custody of batches.
- Anyone can verify a batch, while the Regulator can recall batches.

Key properties:
- Single-contract design (no traits or cross-contract calls).
- Explicit role-based access control managed by a Regulator.
- Immutable history of transfers and adverse event reports.

## Roles
- Regulator: Initializes and manages role whitelists; can recall batches.
- Manufacturer: Creates batches and performs first transfer.
- Distributor: Custody in transit between manufacturer and pharmacy.
- Pharmacy: Final receiver; may report adverse events.

## Batch Lifecycle
1. Regulator initializes once via `init-regulator`.
2. Regulator whitelists role principals (manufacturers, distributors, pharmacies).
3. Manufacturer calls `create-batch` with batch metadata.
4. Custody transfers via `transfer-custody` (manufacturer → distributor → pharmacy).
5. Regulator may call `recall-batch` to mark a batch unsafe (transfers disabled).
6. Anyone can call `get-batch`/`verify-batch` to check authenticity and status.

## Data Model (Simplified)
- Batches: `{ batch-id, name, manufacturer, mfg-date, exp-date, custodian, active, recalled }`
- Transfer Log: `{ log-id, batch-id, from, to, memo, timestamp }`
- Adverse Events: `{ log-id, batch-id, reporter, severity, note, timestamp }`
- Role Whitelists: maps of principal → bool for each role.

## Public Interface (Selected)
- `init-regulator ()` – set the regulator (one-time).
- `add-manufacturer p`, `add-distributor p`, `add-pharmacy p` – regulator-only.
- `remove-* p` – regulator-only removals.
- `create-batch batch-id name mfg-date exp-date` – manufacturer-only.
- `transfer-custody batch-id to memo` – only current custodian; respects role flows.
- `recall-batch batch-id reason` – regulator-only.
- `report-adverse batch-id severity note` – distributor/pharmacy-only.
- View functions like `get-batch`, `get-transfer`, `get-adverse`, `verify-batch`.

## Development
Prerequisites: Clarinet.

- Create project: `echo "y" | clarinet new pharmachain`
- Create contract scaffold: `clarinet contract new pharmachain`
- Check syntax: `clarinet check`

This repository already includes:
- `Clarinet.toml` and `package.json` from Clarinet scaffolding
- `contracts/pharmachain.clar` (implementation)
- Docs in `docs/`

## Disclaimer
This sample is for demonstration and testing. Review and audit before mainnet use.
