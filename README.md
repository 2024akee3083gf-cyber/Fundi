# FUNDI 0.1.0
## Build the APK (no laptop compiling)
1. Create a private GitHub repository and upload everything here, including `.github/`.
2. Open Actions → Build APK and wait for it to finish (check your free Actions minutes).
3. Download the `fundi-apk` artifact, unzip it and install on your phone.

## Connect providers
Create a key in the provider's developer console (Anthropic, OpenAI, Google AI Studio, DeepSeek, Z.ai, Groq, OpenRouter).
In the app: Settings → provider → paste → Save and test. Access may be paid or limited.

## Security
Keys use Android secure storage but cannot be guaranteed secret on a device. Not suitable for public distribution as is.

## Permanent signing key (do this before installing 0.2.0)
1. In a private repository: Settings → Secrets and variables → Actions, add secret `KS_PASS` (6+ characters).
2. Actions → Make signing key → Run. Download the artifact and copy the text into a new secret `KS_BASE64`.
3. Back up that text and password privately, then delete the artifact.
4. Run Build APK. Uninstall the old app first (this erases its history and keys), then install.

## Limitations
0.2.0 is untested. Pricing, context size and tokens appear only when a provider reports them.
The custom icon applies on Android 8 and later.
