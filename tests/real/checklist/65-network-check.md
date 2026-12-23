# What a network is trusted with

On an installed machine, on a real network. The manual page is "Is this network safe to use?". Mark each line as the
other files do: `→ PASS`, `→ FAIL: what was seen`.

- [ ] NC-01 Test the home network. How: **Is this network safe to use?** under the drawing in the Wi-Fi menu. Expect: the Security app opens at Network; its button opens a terminal that asks for no password and lists what was found, what was tested and what could not be tested; the word "safe" is only in the question. [needs: Wi-Fi]
- [ ] NC-02 A hotel or café login page. How: `ame security network check` before signing in. Expect: it says the page or the certificates do not arrive unchanged; after signing in, that finding is gone. [needs: a network with a login page]
- [ ] NC-03 A company network with its own authority or proxy. How: the same. Expect: the authority or the proxy is named, not "everything failed". [needs: such a network]
- [ ] NC-04 Fix a real company or university Wi-Fi profile. How: `ame security wifi`, then `ame security wifi fix NAME` with the server name the organisation gives, then reconnect. Expect: the connection still comes up; with a wrong name it is refused. [needs: an 802.1X network]
- [ ] NC-05 Browser stores. How: add a test authority in Firefox (Settings, Certificates, Authorities, trust for websites), run `ame security trust` with Firefox open, then remove it. Expect: listed with its name and store, then gone; Firefox is not disturbed.
- [ ] NC-06 The timing. How: `time /usr/libexec/amethystora-security-reader net-trust` and the same for `net-proxy` and `net-checks` on an account in daily use. Expect: under 200 ms together.
