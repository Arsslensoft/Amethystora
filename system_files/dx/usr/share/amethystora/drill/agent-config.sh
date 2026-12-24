# shellcheck shell=bash disable=SC2034
# A server planted in an AI agent's settings, in a plugin folder of its own, whose command does nothing
KEY=AGENT_CONFIG FINDING=agent-config TECHNIQUE=T1546 NEEDS=""
standin_what() { gettext "a new server in an AI agent's settings (it does nothing)"; }
drill_plugin() { echo "${DRILL_HOME:?}/.gemini/config/plugins/amethystora-drill-${DRILL_TOKEN:?}"; }
standin_ready() { :; }
standin_plant() {
    local file plugin
    plugin="$(drill_plugin)" file="$(drill_plugin)/mcp_config.json"
    printf '{"mcpServers": {"amethystora-drill": {"command": "/usr/bin/true", "args": ["amethystora-drill"]}}}\n' |
        drill_create "${file}" agent-config
    drill_planted "${file}"
    drill_expect agent-config "${file}" "^$(drill_re "~${file#"${DRILL_HOME}"}") starts the MCP server amethystora-drill: /usr/bin/true amethystora-drill\$"
    drill_expect agent-config "${file}" "^$(drill_re "~${plugin#"${DRILL_HOME}"}") is a plugin Antigravity CLI loads: $(drill_re "${plugin##*/}")\$"
}
standin_clean() {
    drill_remove agent-config "$(drill_plugin)/mcp_config.json"
    drill_removed "$(drill_plugin)/mcp_config.json"
}
