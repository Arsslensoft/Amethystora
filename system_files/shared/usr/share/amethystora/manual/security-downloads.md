# Checking a download, and a test browser

Developer image

## Check this download

Right-click a file in Files and pick **Scripts → Check this download**, or:

```bash
ame security verify app.tar.gz
ame security verify --sha256 VALUE app.iso     # the checksum from the maker's page
ame security verify --key maker.pub app.tar.gz # their public key
```

It looks beside the file for what its maker published: `FILE.sha256`, `SHA256SUMS` or a `-CHECKSUM` list (signed or not),
and `FILE.sig`, `.asc`, `.minisig` or `.sigstore.json`. SSH and GPG signatures are checked with programs in the image,
minisign and signify with the tools container, Sigstore with cosign (148 MB, downloaded the first time, after asking).
`--repo OWNER/NAME` asks GitHub for its attestation of the file, with `gh` if you have it.

**What a result means.** A signature that matches proves the file is what the holder of that key signed. It does not say
who that is: compare the fingerprint it prints with the one on the maker's own page. A checksum from the same place as the
file only shows the download is complete and unchanged, since whoever changed the file could change the list. A key found
in the same folder is said to be from there. It never says a file is safe.

**What is sent, and only after you say yes:**

- A missing GPG key (`--fetch-key`, which the Files entry uses): fetched from keys.openpgp.org, which sees your address and
  the key's number. It is used for this check and not added to your keys.
- A Sigstore signature with no key: Sigstore's server (tuf-repo-cdn.sigstore.dev) sees your address, not the file.
  A signature made with a key is checked with no network at all.
- `--repo`: GitHub sees your address and the file's SHA-256.

## A browser for testing

```bash
ame security test-browser --proxy 127.0.0.1:8080 --ca proxy-ca.pem
ame security test-browser --keep https://app.example/
```

It starts Firefox with a new profile, sends everything through the proxy you name (your computer's own addresses too),
and trusts the proxy's certificate authority **in that profile only**. Your everyday profile is never opened, and nothing
else on the computer trusts that authority. The profile is deleted when you close the browser; `--keep` keeps one and uses
it again with `--keep`. The proxy is your choice; the [security lab kit](kits.md) has ZAP.

## Questions

**The signature is fine but the file is signed with a key I do not know.** Get the fingerprint from the maker's own site,
over a connection you trust, and compare all of it.

**Nothing was checked.** The command says so, and prints the file's SHA-256 to compare with the maker's page.

See also: [Running code you do not trust](untrusted-code.md), [Untrusted files and known holes](security-tools.md).
