# طريقة بناء CLINIT على Windows وAndroid

## قبل البداية
1. ثبّت Flutter stable من flutter.dev ثم افتح PowerShell واكتب `flutter doctor -v`.
2. ثبّت Visual Studio (برنامج Visual Studio الكامل، وليس VS Code وحده) مع Desktop development with C++ لبناء Windows.
3. ثبّت Android Studio وAndroid SDK وJDK وقبول الرخص: `flutter doctor --android-licenses`.
4. يجب توفر إنترنت أثناء `flutter pub get` ومرحلة native-assets لبناء sqlite3mc.

## Windows
شغّل `BUILD_WINDOWS.bat` من جذر المجلد. السكربت سينشئ مجلدات runner الضرورية إن لم تكن موجودة ثم يجري التحليل والاختبار ويبني تطبيق Release.

المجلد الناتج: `build\windows\x64\runner\Release\` — انقل **المجلد كله** مع DLLs وليس ملف EXE وحده.

## Android
شغّل `BUILD_ANDROID.bat`. الناتج: `build\app\outputs\flutter-apk\app-release.apk`.
يجب إعداد مفتاح توقيع إنتاجي خاص بك قبل نشر التطبيق. إن أردت التوزيع عبر المتجر أنشئ AAB عبر `flutter build appbundle --release` بعد إعداد التوقيع الصحيح.

## عند ظهور خطأ
- `flutter analyze` يجب أن ينتهي بلا أخطاء؛ أي خطأ يوقف السكربت.
- إذا تعذّر sqlite3mc فلا تستخدم SQLite العادي بديلاً صامتاً؛ البرنامج مصمم لرفض فتح قاعدة غير مشفرة.
- إذا لم يتمكن Flutter من إنشاء native runners نفّذ يدوياً: `flutter create --project-name clinit --platforms=windows,android .` ثم أعد البناء.
- ملف SRS الكامل وقائمة الثغرات ضمن `docs/` لتكملة البرمجة دون إلغاء المتطلبات.

**لا تستخدم البرنامج حالياً مع ملفات مرضى حقيقية؛ تكامل LAN وصلاحيات الأجهزة والتراخيص وDrive/الاستعادة غير مكتمل ولم يُختبر بناء المصدر هنا بسبب عدم توفر Flutter SDK.**
