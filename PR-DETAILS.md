Member Governance System

Overview
Adds an independent governance module enabling member management of DAO operational parameters and privileges through proposals, voting with delegation, and timelocked execution. The feature is self-contained and does not call other contracts.

Technical Implementation
- Contract: contracts/member-governance.clar (Clarity v3)
- State: members, proposals, receipts, delegations, and governance parameters
- Functions: bootstrap-add-member, bootstrap-finalize, propose, delegate, vote, vote-as, queue, execute, is-member, member-weight
- Actions: update governance parameters, add/remove members, set member weights
- Errors: explicit uint codes with descriptive mapping

Testing and Validation
- Contract passes clarinet check for syntax validation
- Comprehensive test suite covers bootstrap, proposal lifecycle, delegation, quorum, queue, and timelocked execution
- npm test runs clarinet check for validation
- CI pipeline configured to run Clarinet syntax check on push
- All new files normalized to LF line endings

Security and Compliance
- No cross-contract calls or traits
- Complete self-contained governance system
- Proper error handling and validation
- Token only used via environment variable
