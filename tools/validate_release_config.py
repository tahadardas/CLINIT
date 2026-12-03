import argparse
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def pubspec_version() -> str:
    content = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"^version:\s*([^\s#]+)", content, flags=re.MULTILINE)
    if match is None:
        raise SystemExit("pubspec.yaml does not contain a version.")
    return match.group(1)


def validate_android_signing_policy() -> None:
    gradle = (ROOT / "android" / "app" / "build.gradle.kts").read_text(encoding="utf-8")
    required_tokens = (
        "CLINIT_REQUIRE_PRODUCTION_SIGNING",
        "CLINIT_ANDROID_KEYSTORE_PATH",
        'create("productionRelease")',
    )
    missing = [token for token in required_tokens if token not in gradle]
    if missing:
        raise SystemExit(f"Android production signing gate is incomplete: {', '.join(missing)}")
    if 'signingConfig = signingConfigs.getByName("debug")' in gradle:
        raise SystemExit("Android release configuration still permits automatic debug signing.")


def validate_windows_installer_policy() -> None:
    installer = (ROOT / "installer" / "windows" / "clinit.nsi").read_text(encoding="utf-8")
    workflow = (ROOT / ".github" / "workflows" / "signed_release_candidate.yml").read_text(encoding="utf-8")
    required_installer_tokens = (
        "SetCompressor /SOLID zlib",
        "RequestExecutionLevel user",
        "!uninstfinalize",
        "!finalize",
        "WriteUninstaller",
        'Section "Uninstall"',
    )
    missing = [token for token in required_installer_tokens if token not in installer]
    if missing:
        raise SystemExit(f"Windows installer safety policy is incomplete: {', '.join(missing)}")

    uninstall_section = installer.split('Section "Uninstall"', maxsplit=1)[1]
    forbidden_uninstall_tokens = ("$APPDATA", "*.sqlite", "*.clinicbak", "*.db", "attachments")
    unsafe = [token for token in forbidden_uninstall_tokens if token.lower() in uninstall_section.lower()]
    if unsafe:
        raise SystemExit(f"Windows uninstaller may target patient data: {', '.join(unsafe)}")

    required_workflow_tokens = (
        "choco install nsis --version=3.13.0",
        "tools\\sign_windows_artifact.ps1",
        "Smoke-test install and uninstall",
    )
    missing_workflow = [token for token in required_workflow_tokens if token not in workflow]
    if missing_workflow:
        raise SystemExit(f"Signed Windows installer workflow is incomplete: {', '.join(missing_workflow)}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Validate a controlled CLINIT release-candidate request.")
    parser.add_argument("--version", required=True)
    parser.add_argument("--confirmation", required=True)
    args = parser.parse_args()

    actual_version = pubspec_version()
    if args.version != actual_version:
        raise SystemExit(f"Requested version {args.version!r} does not match pubspec version {actual_version!r}.")
    if args.confirmation != "SIGNED-RC":
        raise SystemExit("Release confirmation must be exactly SIGNED-RC.")

    validate_android_signing_policy()
    validate_windows_installer_policy()
    print(f"PASS: release request {actual_version} uses the external Android and Windows signing gates.")


if __name__ == "__main__":
    main()

