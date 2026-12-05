//! Registrable domains (eTLD+1), which the reports group sites by: `example.co.uk` for `www.example.co.uk`. The engine never parses a
//! public suffix itself (contract section 2): the client does, here.
//!
//! The Public Suffix List is read from the system's copy when there is one (`/usr/share/publicsuffix/public_suffix_list.dat`, the
//! package `publicsuffix-list`), and otherwise from a short list of the multi-label suffixes and shared hosts that logins are most
//! often under. **That short list is a simplification**: a host under a suffix it lacks is taken to be under its last label alone, so
//! two sites of one such suffix read as one. Its rules, the wildcards and the exceptions are the list's own.

use std::collections::HashSet;
use std::sync::OnceLock;

/// Where the system keeps the list, if it keeps it as text
pub const SYSTEM_LIST: &str = "/usr/share/publicsuffix/public_suffix_list.dat";

/// Labels of government domains, which share their suffix between services and often are suffixes themselves (`service.gov.uk`):
/// a host with one of them after its first label stays as it is, as kemlock-core's `registrableDomain` has it
const GOVERNMENT_LABELS: [&str; 9] = ["gov", "gouv", "govt", "gob", "gv", "go", "state", "admin", "mil"];

/// The suffixes the short list holds: the common multi-label ones, and hosts anyone can open a site under
const BUILT_IN: &str = "\
co.uk org.uk ac.uk gov.uk me.uk ltd.uk plc.uk net.uk sch.uk
com.au net.au org.au edu.au gov.au id.au asn.au
co.nz org.nz net.nz govt.nz ac.nz school.nz
co.jp ne.jp or.jp ac.jp go.jp ad.jp ed.jp gr.jp
com.br net.br org.br gov.br edu.br
com.cn net.cn org.cn gov.cn edu.cn
co.in net.in org.in gov.in ac.in firm.in gen.in ind.in
co.za org.za net.za gov.za ac.za
co.kr or.kr go.kr ac.kr ne.kr
co.il org.il net.il ac.il gov.il
co.id or.id web.id ac.id go.id
co.th in.th ac.th go.th or.th
com.mx org.mx gob.mx edu.mx net.mx
com.ar net.ar org.ar gob.ar edu.ar
com.tr net.tr org.tr gov.tr edu.tr
com.sg net.sg org.sg gov.sg edu.sg
com.hk net.hk org.hk gov.hk edu.hk
com.tw net.tw org.tw gov.tw edu.tw
com.ua net.ua org.ua gov.ua edu.ua
com.pl net.pl org.pl gov.pl edu.pl
com.ru net.ru org.ru
com.es org.es nom.es gob.es edu.es
com.pt org.pt gov.pt edu.pt
com.my net.my org.my gov.my edu.my
com.ph net.ph org.ph gov.ph edu.ph
com.vn net.vn org.vn gov.vn edu.vn
com.eg org.eg gov.eg edu.eg
com.sa org.sa gov.sa edu.sa
com.ng org.ng gov.ng edu.ng
com.pk org.pk gov.pk edu.pk
com.co org.co gov.co edu.co
com.pe org.pe gob.pe edu.pe
com.ve org.ve gob.ve edu.ve
com.de org.de
co.ke or.ke go.ke ac.ke
co.tz or.tz go.tz ac.tz
github.io gitlab.io blogspot.com herokuapp.com netlify.app vercel.app pages.dev web.app firebaseapp.com appspot.com
azurewebsites.net myshopify.com wixsite.com cloudfront.net amazonaws.com workers.dev onrender.com fly.dev";

/// A Public Suffix List: the rules, the wildcards (`*.ck` is held as `ck`) and the exceptions (`!www.ck` is held as `www.ck`)
#[derive(Default)]
pub struct Psl {
    exact: HashSet<String>,
    wildcard: HashSet<String>,
    exception: HashSet<String>,
}

impl Psl {
    /// A list in the format of publicsuffix.org's `public_suffix_list.dat`: one rule a line, `//` for a comment
    pub fn parse(text: &str) -> Psl {
        let mut list = Psl::default();
        for line in text.lines() {
            let rule = line.split_whitespace().next().unwrap_or("");
            if rule.is_empty() || rule.starts_with("//") {
                continue;
            }
            let rule = rule.to_lowercase();
            if let Some(rest) = rule.strip_prefix("*.") {
                list.wildcard.insert(rest.to_string());
            } else if let Some(rest) = rule.strip_prefix('!') {
                list.exception.insert(rest.to_string());
            } else {
                list.exact.insert(rule);
            }
        }
        list
    }

    /// The short list
    pub fn built_in() -> Psl {
        let mut list = Psl::default();
        list.exact.extend(BUILT_IN.split_whitespace().map(str::to_string));
        list
    }

    /// The list the system has if it parses to something, else the short one
    pub fn load() -> Psl {
        match std::fs::read_to_string(SYSTEM_LIST) {
            Ok(text) if text.len() < 8 * 1024 * 1024 => {
                let list = Psl::parse(&text);
                if list.exact.len() > 1000 { list } else { Psl::built_in() }
            }
            _ => Psl::built_in(),
        }
    }

    /// The list, loaded once
    pub fn shared() -> &'static Psl {
        static LIST: OnceLock<Psl> = OnceLock::new();
        LIST.get_or_init(Psl::load)
    }

    /// How many labels of `labels` (a host's, first to last) are its public suffix
    fn suffix_labels(&self, labels: &[&str]) -> usize {
        for at in 0..labels.len() {
            let candidate = labels[at..].join(".");
            if self.exception.contains(&candidate) {
                return labels.len() - at - 1;
            }
            if self.exact.contains(&candidate) {
                return labels.len() - at;
            }
            if at + 1 < labels.len() && self.wildcard.contains(&labels[at + 1..].join(".")) {
                return labels.len() - at;
            }
        }
        // The default rule: the last label alone
        1
    }

    /// The registrable domain of a host (lower case, as `host_of` makes it): the suffix and one label more. An address, a host with
    /// fewer than three labels that is not under a longer suffix, a government host and a host that is itself a suffix stay as they are.
    pub fn registrable(&self, host: &str) -> String {
        let lower = host.trim().to_lowercase();
        if lower.starts_with('[') || is_ipv4(&lower) {
            return lower;
        }
        let labels: Vec<&str> = lower.split('.').collect();
        if labels.len() <= 2 && self.suffix_labels(&labels) < labels.len() {
            return lower;
        }
        if labels.len() > 2 && labels[1..].iter().any(|label| GOVERNMENT_LABELS.contains(label)) {
            return lower;
        }
        let suffix = self.suffix_labels(&labels);
        if suffix >= labels.len() {
            return lower;
        }
        labels[labels.len() - suffix - 1..].join(".")
    }
}

fn is_ipv4(host: &str) -> bool {
    let parts: Vec<&str> = host.split('.').collect();
    parts.len() == 4 && parts.iter().all(|part| (1..=3).contains(&part.len()) && part.bytes().all(|b| b.is_ascii_digit()))
}

/// The registrable domain of an address a person typed or an import brought (`https://www.example.co.uk/login`), or none when it
/// names no host (`host_of`'s rules)
pub fn registrable_of_address(psl: &Psl, address: &str) -> Option<String> {
    crate::kemlock::sync::items::host_of(address).map(|host| psl.registrable(&host))
}
