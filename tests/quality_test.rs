use clap::Parser;
use std::process::Command;
use translate_rs::cli::Cli;
use translate_rs::engine::AppleTranslator;
use translate_rs::types::Quality;

#[test]
fn test_quality_flag_defaults_to_low() {
    let cli = Cli::try_parse_from(["translate", "--to", "en"]).unwrap();
    assert_eq!(cli.quality, Quality::Low);
}

#[test]
fn test_quality_flag_accepts_low_and_high() {
    let low = Cli::try_parse_from(["translate", "--to", "en", "--quality", "low"]).unwrap();
    assert_eq!(low.quality, Quality::Low);

    let high = Cli::try_parse_from(["translate", "--to", "en", "--quality", "high"]).unwrap();
    assert_eq!(high.quality, Quality::High);
}

#[test]
fn test_quality_flag_rejects_unknown_or_wrong_case() {
    assert!(Cli::try_parse_from(["translate", "--to", "en", "--quality", "best"]).is_err());
    assert!(Cli::try_parse_from(["translate", "--to", "en", "--quality", "medium"]).is_err());
    assert!(Cli::try_parse_from(["translate", "--to", "en", "--quality", "HIGH"]).is_err());
}

#[test]
fn test_translator_stores_quality() {
    assert_eq!(AppleTranslator::new().quality(), Quality::Low);
    assert_eq!(AppleTranslator::with_quality(Quality::High).quality(), Quality::High);
}

#[test]
fn test_cli_help_documents_quality() {
    let bin = env!("CARGO_BIN_EXE_translate");
    let out = Command::new(bin).arg("--help").output().unwrap();
    assert!(out.status.success());
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(stdout.contains("--quality"), "help output missing --quality: {stdout}");
}

#[test]
fn test_cli_rejects_unknown_quality() {
    let bin = env!("CARGO_BIN_EXE_translate");
    let out = Command::new(bin)
        .args(["--to", "en", "--quality", "best", "Hallo"])
        .output()
        .unwrap();
    assert!(!out.status.success());
    let stderr = String::from_utf8_lossy(&out.stderr);
    let stdout = String::from_utf8_lossy(&out.stdout);
    assert!(stderr.contains("quality"), "stderr: {stderr}");
    assert!(stdout.is_empty(), "stdout should be empty: {stdout}");
}

#[test]
fn test_cli_quality_low_never_warns() {
    let bin = env!("CARGO_BIN_EXE_translate");
    let out = Command::new(bin)
        .args([
            "--detect-only",
            "--quality",
            "low",
            "Das ist ein deutscher Satz mit genug Worten.",
        ])
        .output()
        .unwrap();
    assert!(out.status.success(), "stderr: {}", String::from_utf8_lossy(&out.stderr));
    let stdout = String::from_utf8_lossy(&out.stdout);
    let stderr = String::from_utf8_lossy(&out.stderr);
    assert!(stdout.starts_with("de"), "stdout: {stdout}");
    assert!(!stderr.contains("warning"), "stderr: {stderr}");
}

#[test]
fn test_cli_quality_high_warns_iff_unavailable() {
    let bin = env!("CARGO_BIN_EXE_translate");
    let out = Command::new(bin)
        .args([
            "--detect-only",
            "--quality",
            "high",
            "Das ist ein deutscher Satz mit genug Worten.",
        ])
        .output()
        .unwrap();
    assert!(out.status.success(), "stderr: {}", String::from_utf8_lossy(&out.stderr));
    let stdout = String::from_utf8_lossy(&out.stdout);
    let stderr = String::from_utf8_lossy(&out.stderr);
    assert!(stdout.starts_with("de"), "stdout: {stdout}");
    let warned = stderr.contains("falls back to lowLatency");
    let fallback_expected = AppleTranslator::with_quality(Quality::High)
        .high_fidelity_fallback_reason()
        .is_some();
    assert_eq!(warned, fallback_expected, "stderr: {stderr}");
}
