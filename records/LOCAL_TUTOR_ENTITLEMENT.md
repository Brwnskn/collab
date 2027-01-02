# Tutor-only entitlement correction — follow-up to the v10 local tutor draft

Apply after CollabRater-v10-Local-Tutor-DRAFT.patch, NOT directly to base
v10. The completed v11 was not supplied for this review; Claude must
integrate these changes if v11 has a different implementation.

The existing subscription/free-plan rules are unchanged. The tutor is
for learning CollabRater only. It is not a key, paid status, subscription,
quota allowance, or proof of working provider credentials. Setup can
offer free local tutoring but must not complete ordinary keyed onboarding
with a tutor response alone. A working keyed AI must be explicitly
chosen for the ordinary first question. A 32-bit device (or a
64-bit device without the model installed) does not get a new entitlement.

The tutor path is local Help only: no attachments, general questions,
research, pictures, study tool, external web or API calls, or cloud
fallback. General tasks require active credentials for their recipients
in production, then continue through the existing plan allowance and
safety checks. In tutor mode the answer must exactly match one of the
approved localized Help topics retrieved for that request. If no topic
matches, refuse without using another AI. Do not treat a keyword check
as a security boundary: the approved-output check is the actual limit.

Five earlier tutor tests were retained/updated, and four regression tests
were added. They must be run with the full app suite. No Flutter/Dart
SDK is installed in the local review environment, so no runtime pass is
claimed. Patch syntax and application were checked only. No upload to
GitHub or Android build was initiated.
