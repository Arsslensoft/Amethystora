# Security: the kit, checking downloads, the test browser and the security lab

Walk the lab items on a developer image (amethystora-dx). The lab downloads about 350 MB the first time.

- [ ] DS-KIT-01 A security device. How: `ame system lab-devices on`, plug in a Flipper Zero, a Proxmark3, a ChameleonUltra or a Bus Pirate, open the kit's app (`ame apps kits`, Security hardware). Expect: the app reaches the device with no password and no group; no modem window or message about a modem. [needs: the device]
- [ ] DS-KIT-02 Check a download from Files. How: download an ISO and its signed checksum file, right-click it, Scripts, Check this download. Expect: a terminal says what matched and what that proves, and never "safe"; a GPG key is fetched only after your yes. [needs: network]
- [ ] DS-KIT-03 The test browser and a real proxy. How: ZAP or Burp on 127.0.0.1:8080, `ame security test-browser --proxy 127.0.0.1:8080 --ca ca.pem https://example.org`. Expect: the proxy shows the request, no certificate warning; your everyday Firefox still warns for that proxy's certificate. [needs: a proxy]
- [ ] DS-KIT-04 A challenge box. How: `ame lab box new pwn`, `enter`, run `gdb` on a small program, `ping 1.1.1.1`. Expect: the download is asked first; gdb steps; nothing on the network answers. [needs: dx, network]
- [ ] DS-KIT-05 A room on your own second machine. How: a room whose targets file names only that machine's address, `ame lab room enter`, `nmap` it, then `ping` another address of the same network. Expect: the scan finds its ports; the other address does not answer; `ame lab room status` shows the scope. [needs: dx, a second machine]
- [ ] DS-KIT-06 A room through a VPN. How: the same with `--vpn` and a WireGuard file for a server of your own, and `tcpdump` on the server. Expect: the room's packets arrive by the tunnel only; with the server stopped nothing leaves the computer for the target. [needs: dx, a WireGuard server]
- [ ] DS-KIT-07 A sample machine. How: `ame lab vm some.qcow2 --files ./folder`. Expect: a window; `ip link` inside shows no card but loopback; the folder is readable and not writable; after closing, the disk file is unchanged. [needs: dx, KVM]
