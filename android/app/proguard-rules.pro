# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0

# Keep JNI bridge native methods intact under R8 full-mode shrinking.
-keepclasseswithmembernames,includedescriptorclasses class org.crispvane.tockslip.core.TockslipNativeBridge {
    native <methods>;
}
