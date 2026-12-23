//! What the agent may not do with the developer commands of `ame dev` (never.rs asks here): delete folders or saved
//! databases, run a command inside another one, change which name and key commits carry, or loosen the secret check.

/// The recipes' words after `ame dev`
pub fn recipe(words: &[&str]) -> Option<String> {
    let why = match words {
        ["clean", rest @ ..] if !rest.contains(&"--json") => {
            "deleting a project's build folders is the user's: they tick them; the agent may list them with --json"
        }
        ["profile", ..] => "it runs a command inside another: the user profiles their programs",
        ["secrets", "off" | "allow", ..] => "loosening the check for secrets before a commit is the user's",
        ["identity", "add" | "remove", ..] => "which name and key commits carry is the user's to change",
        // A debugger runs any command typed into it, and reads what was in the crashed program's memory
        ["crash", "debug", ..] => "a debugger runs commands of its own: the user debugs their programs",
        _ => return None,
    };
    Some(why.into())
}

/// The helpers by their own names
pub fn helper(program: &str, args: &[String]) -> Option<String> {
    if program == "coredumpctl" && args.iter().any(|arg| arg == "debug" || arg == "gdb") {
        return recipe(&["crash", "debug"]);
    }
    let name = program.strip_prefix("amethystora-dev-")?;
    if name == "states" {
        return args
            .first()
            .filter(|verb| verb.as_str() != "states")
            .map(|_| "saved databases are the user's to make, restore and delete".into());
    }
    let mut words = vec![name];
    words.extend(args.iter().map(String::as_str));
    recipe(&words)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn refused(words: &str) -> bool {
        let words: Vec<String> = words.split(' ').map(str::to_string).collect();
        let strs: Vec<&str> = words.iter().map(String::as_str).collect();
        match (strs[0].strip_prefix("amethystora-"), strs[0]) {
            (None, "coredumpctl") => helper(strs[0], &words[1..]).is_some(),
            (Some(_), _) => helper(strs[0], &words[1..]).is_some(),
            (None, _) => recipe(&strs).is_some(),
        }
    }

    #[test]
    fn what_deletes_wraps_or_loosens_is_the_users() {
        for words in [
            "clean",
            "clean ~/code",
            "profile -- rm -rf x",
            "secrets off",
            "secrets allow 00",
            "identity add work",
            "identity remove work",
            "crash debug 42",
            "coredumpctl debug 42",
            "coredumpctl gdb",
            "amethystora-dev-crash debug 42",
            "amethystora-dev-clean",
            "amethystora-dev-profile -- id",
            "amethystora-dev-secrets off",
            "amethystora-dev-identity add w",
            "amethystora-dev-states restore db x",
            "amethystora-dev-states drop db x",
        ] {
            assert!(refused(words), "{words}");
        }
        for words in [
            "clean --json",
            "secrets",
            "secrets on",
            "secrets status",
            "identity",
            "identity list",
            "doctor",
            "crash last",
            "crash trace 42",
            "coredumpctl list",
            "amethystora-dev-clean --json",
            "amethystora-dev-states states db",
            "amethystora-dev-vm list",
        ] {
            assert!(!refused(words), "{words}");
        }
    }
}
