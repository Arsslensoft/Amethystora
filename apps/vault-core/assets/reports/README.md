# Report data and vectors

`strength_data.json`, `breaches.json`, `two_factor.json` and `passkeys.json` here, and `../../tests/vectors/reports/` (`strength.json`, `strength_case.json` and
`phase1/*.json`), are **copies** of kemlock-core's `data/reports` and `test/vectors/reports` (the Kemlock security-reports contract,
`docs/security-reports.md` there), byte for byte. Never edit them here: a change is made in kemlock-core, and copied.

`tests/reports_strength.rs` holds the SHA-256 of `strength_data.json`, `strength.json` and `strength_case.json`, and fails when a copy is not the file of the commit
of kemlock-core this tree is pinned to. When the pin moves, copy the files again and update the three constants with `sha256sum`.

The sums of the other three data files at the commit they were copied from (their licences are in NOTICE):

    771cf795b4efabb2adc9d23d8f3a31f73623faf2610dafba0562fe2d3fa5cbc1  breaches.json
    9aaeae407154eedf0350324d093527ed43a55f7dd2297982fa6860e7f850af5a  two_factor.json
    c639a5b7e66ab533e2d2f2beec96d09b60678db278f357243cc5b10e53e5379a  passkeys.json
