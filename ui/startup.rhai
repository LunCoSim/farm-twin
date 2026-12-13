fn install(policies) {
    let results = [];
    for p in policies {
        results.push(install_manifest_policy(p.hook, p.entry, p.source, p.policy_file, p.deterministic, p.required));
    }
    results
}
