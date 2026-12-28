# Devices to test
Carl's decisions, Dec 28, 2026: Android 9 (2018) and newer, no longer Android 7. The oldest and the newest phones, and as many as the free allowance permits. iPhones from 2018 (XS, XR) to the newest. Google's phones were read from Test Lab's catalog of Dec 19, 2026. Check it again before use.

| No. | Device | Where | Status |
| --- | --- | --- | --- |
| 1 | Small phone, Android 9 | Pretend phone, in the Android build | Runs with the next build |
| 2 | Pixel 6, Android 15 | Pretend phone, in the Android build | Runs with the next build |
| 3 | Pixel 3 (blueline), Android 9 | Real phone, Test Lab | After the build |
| 4 | Pixel 11 (cubs), Android 17 | Real phone, Test Lab | After the build |
| 5 | Galaxy A26 5G (a26x), Android 16 | Real phone, Test Lab | After the build |
| 6 | Moto G 2025 (kansas), Android 15 | Real phone, Test Lab | After the build |
| 7 | OnePlus 11 (CPH2449), Android 14 | Real phone, Test Lab | After the build |
| 8 | More: Xiaomi 14, Oppo A38, Galaxy S9, a tablet | Real phones, Test Lab, five a day | On the following days |
| 9 | Carl's phone and tablet: microphone, voices, Wi-Fi, mobile data, backup moved from one to the other | Carl | Open |
| 10 | Windows, Intel or AMD | Needs a Windows build | Later |
| 11 | Windows, Snapdragon. Only an Intel copy is made so far | Needs a Windows build | Later |
| 12 | iPhone XS or XR, stays on iOS 18 | A tester. Test Lab has only iPhone 16 Pro and iPhone SE 3 | Later, needs the Apple account ($99 a year) |
| 13 | iPhone 18 Pro, iOS 27 | A tester | Later, same |
| 14 | Linux, Ubuntu 22.04 and newest | Needs a Linux build | Later |
| 15 | Amazon Fire tablet, Fire OS 7 or newer | A tester. Payments need Amazon's own system | Later |
| 16 | Delete my account: sign up, delete it in the app, sign in again. In the test copy accounts are only on the device | Carl's friend | Open |

Test Lab needs a Firebase project on Carl's Google account. Free plan: 5 runs a day on real phones, 10 on pretend ones. It closes on Sep 30, 2027.
The build also leaves two files on the branch `android-phone-test` for Test Lab: the app without the tester lock, and the test that uses it (tools/phone_test_files.sh). Join the pieces with `cat`. If that step fails, Carl's own copy is still made. Written, not run.
