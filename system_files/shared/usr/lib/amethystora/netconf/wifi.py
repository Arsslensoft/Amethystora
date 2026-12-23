"""N2: which saved Wi-Fi networks this computer would join anywhere, call out by name, or join without checking the
server. classify() is a function of one profile's settings, as NetworkManager's D-Bus gives them."""

GROUPS = ("open", "unchecked", "wep", "hidden")
ENTERPRISE = ("wpa-eap", "wpa-eap-suite-b-192", "ieee8021x")
# Methods that show the server a certificate to check; the others have nothing to check
CERTIFICATE_METHODS = ("peap", "ttls", "tls", "fast")
SERVER_NAMES = ("domain-suffix-match", "domain-match", "altsubject-matches", "subject-match")


def is_station(settings):
    """A Wi-Fi network this computer joins, not one it offers."""
    return settings.get("connection", {}).get("type") == "802-11-wireless" and \
        settings.get("802-11-wireless", {}).get("mode", "infrastructure") == "infrastructure"


def classify(settings):
    """The groups a saved profile is in."""
    if not is_station(settings):
        return []
    found = []
    automatic = settings.get("connection", {}).get("autoconnect", True)
    security = settings.get("802-11-wireless-security", {})
    key = security.get("key-mgmt", "")
    if key == "none" or (key == "ieee8021x" and security.get("auth-alg") != "leap" and "802-1x" not in settings):
        found.append("wep")
    elif key in ("", "owe") and automatic:
        # OWE encrypts, and names nobody: any access point with that name is joined, as an open one is
        found.append("open")
    elif key in ENTERPRISE:
        eap = settings.get("802-1x", {})
        methods = eap.get("eap", [])
        if not methods or any(m in CERTIFICATE_METHODS or m == "leap" for m in methods):
            authority = eap.get("ca-cert") or eap.get("system-ca-certs") or eap.get("ca-path")
            if "leap" in methods or not authority or not any(eap.get(n) for n in SERVER_NAMES):
                found.append("unchecked")
    if settings.get("802-11-wireless", {}).get("hidden"):
        found.append("hidden")
    return found
