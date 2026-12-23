# shellcheck shell=bash disable=SC2034
# A program that accepts connections from other machines: a port held open for a few minutes, nothing ever
# accepted or sent
KEY=LISTENERS FINDING=listeners TECHNIQUE=T1571 NEEDS=""
standin_what() { gettext "a program waiting for connections from the network (it answers none)"; }
standin_ready() { :; }
standin_plant() {
    local port="" tries
    spawn_account listeners 'exec /usr/bin/python3 -I -c "
import socket, sys, time
open(\"/proc/self/comm\", \"w\").write(sys.argv[1])
s = socket.socket()
s.bind((\"0.0.0.0\", 0))
s.listen(1)
print(s.getsockname()[1], flush=True)
time.sleep(180)
" "$1"' "drill-${DRILL_TOKEN:?}"
    for ((tries = 0; tries < 50; tries++)); do
        port="$(head -n1 "${DRILL_STATE:?}/listeners.out" 2>/dev/null)"
        [[ "${port}" =~ ^[0-9]+$ ]] && break
        sleep 0.2
    done
    [[ "${port}" =~ ^[0-9]+$ ]] || return 1
    drill_expect listeners - "^drill-${DRILL_TOKEN} accepts connections on port ${port} \\(0\\.0\\.0\\.0\\), which every device on your tailnet can reach\$"
}
standin_clean() { stop_account listeners /usr/bin/python3; }
