use std::path::PathBuf;
use wipa_plugin_host::WipaPluginHost;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("Usage:");
        eprintln!("  wipa-plugin-cli list <plugins_root_dir>");
        eprintln!("  wipa-plugin-cli run <plugin_dir> <input_json>");
        std::process::exit(2);
    }

    match args[1].as_str() {
        "list" => {
            let root = PathBuf::from(&args[2]);
            let plugins = WipaPluginHost::discover_plugins(&root);
            println!(
                "{}",
                serde_json::to_string_pretty(&plugins).unwrap_or_else(|_| "[]".to_string())
            );
        }
        "run" => {
            if args.len() < 4 {
                eprintln!("Missing <input_json> argument.");
                std::process::exit(2);
            }
            let plugin_dir = PathBuf::from(&args[2]);
            let input_json = &args[3];
            let res = WipaPluginHost::run_plugin_dir(&plugin_dir, input_json);
            println!(
                "{}",
                serde_json::to_string_pretty(&res).unwrap_or_else(|_| "{}".to_string())
            );
            if !res.ok {
                std::process::exit(1);
            }
        }
        other => {
            eprintln!("Unknown subcommand: {other}");
            std::process::exit(2);
        }
    }
}
