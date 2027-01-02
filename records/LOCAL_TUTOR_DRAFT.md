# Android-first local tutor — draft against COMPLETE v10
Carl's requirement: the user must be able to learn CollabRater without
buying an API key, subscription to an AI company, or inference credits.

The tutor is Qwen2.5-0.5B-Instruct GGUF (Apache-2.0), run locally through
llamadart. It classifies the question into one of five localized Help
topics, then the application returns the exact approved Help. It is
not a general-purpose conversation model and it is not the safety
classifier. It does not receive documents, images, or prior chats.
Model: https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF
Runtime documentation: https://pub.dev/packages/llamadart
The 491 MB optional model is not in the APK; only the explicit download
confirmation fetches it. Data fees and storage/device requirements still
apply. No remote fallback and no owner inference service. Normal keyed
AIs are separate, manually chosen on Android devices supporting the
starter tutor. The count setting remains 0 through the device maximum;
only the tutor is eligible for automatic seating there, so counts above
one are a ceiling, not a promise to fill with paid or keyed providers.
Other platforms retain the v10 seating behavior pending a platform port.

Release is NOT approved. No Dart/Flutter SDK was available in the local
review environment. Run flutter pub get (regenerates pubspec.lock),
flutter gen-l10n, flutter analyze, the new local_tutor_test.dart and the
full app suite. Check runtime/ABI/API-level compatibility and APK growth,
including the dependency's effects on the other platforms. Do not
publish or build without Carl's authorization. On a physical Android
device verify: consent, cancel, interrupted/failed download, storage
exhaustion, supported/unsupported RAM/ABI, digest validation, airplane
mode after model installation, model selection accuracy (all 33
languages, including Bengali variants), local ear and offline voice,
account switching during loading and answering, and no AI provider
requests or inference charges. Check mixed tables, keyless setup and
zero seats. Native model startup/generation latency and memory have not
been measured. The 33 new UI disclosures are written, not human reviewed.
The old onboarding Help passages claiming a key is required need a
localized revision after Android tutor behavior is verified; the normal
spoken lesson already works independently of the tutor.
