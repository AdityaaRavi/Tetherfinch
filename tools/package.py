"""Embed the CMIO service. Signing is opt-in and requires both provisioning profiles."""
import os
from pathlib import Path
import plistlib
import shutil
import subprocess

app = Path("build/Tetherfinch.app")
host = "dev.tetherfinch.mac"
extension = host + ".camera"
service = app / "Contents/Library/SystemExtensions" / (extension + ".systemextension")
identity = os.getenv("SIGN_IDENTITY")
team = os.environ["TEAM_ID"] if identity else "UNSIGNED"
mach = team + "." + extension


def plist(path, values):
    path.write_bytes(plistlib.dumps(values))


def bundle(path, executable, identifier, kind, extras):
    folder = path / "Contents"
    (folder / "MacOS").mkdir(parents=True, exist_ok=True)
    shutil.copy2(Path("build") / executable, folder / "MacOS" / executable)
    if path == app:
        resources = folder / "Resources"
        resources.mkdir(exist_ok=True)
        shutil.copyfile("assets/Tetherfinch.icns", resources / "Tetherfinch.icns")
        shutil.copyfile("LICENSE.md", resources / "LICENSE.md")
        extras["CFBundleIconFile"] = "Tetherfinch.icns"
    plist(folder / "Info.plist", dict(
        CFBundleIdentifier=identifier, CFBundleName=executable, CFBundleExecutable=executable,
        CFBundleVersion=os.getenv("BUILD_NUMBER", "5"), CFBundleShortVersionString="0.2.0",
        CFBundlePackageType=kind, CFBundleInfoDictionaryVersion="6.0",
        LSMinimumSystemVersion="14.0", **extras))
    profile = folder / "embedded.provisionprofile"
    if not identity:
        if profile.exists():
            raise RuntimeError("Use a clean output directory or supply signing settings")
        return
    key = "APP_PROFILE" if path == app else "CAMERA_PROFILE"
    shutil.copy2(os.environ[key], profile)
    metadata = plistlib.loads(subprocess.check_output(["security", "cms", "-D", "-i", profile]))
    entitlements = {"com.apple.application-identifier": team + "." + identifier,
                    "com.apple.developer.team-identifier": team}
    if path == app:
        entitlements["com.apple.security.application-groups"] = [mach]
        entitlements["com.apple.developer.system-extension.install"] = True
        entitlements["com.apple.security.device.camera"] = True
        entitlements["com.apple.security.device.usb"] = True
    else:
        entitlements["com.apple.security.app-sandbox"] = True
        entitlements["com.apple.security.application-groups"] = [mach]
    if team not in metadata["TeamIdentifier"]:
        raise ValueError("Profile team mismatch")
    ent = Path("build") / (executable + ".entitlements")
    plist(ent, entitlements)
    subprocess.run(["codesign", "--force", "--sign", identity, "--options", "runtime",
                    "--entitlements", ent, path], check=True)


usage = "Tetherfinch makes the connected phone available as a camera in video apps."
bundle(service, "TetherfinchCamera", extension, "SYSX",
       {"CMIOExtension": {"CMIOExtensionMachServiceName": mach}, "NSSystemExtensionUsageDescription": usage})
bundle(app, "Tetherfinch", host, "APPL",
       {"NSSystemExtensionUsageDescription": usage, "NSCameraUsageDescription": usage,
        "NSCameraUseContinuityCameraDeviceType": True})
if identity:
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
else:
    print("Unsigned development bundle. Installation requires provisioning.")
