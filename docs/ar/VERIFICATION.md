# التحقق في Resonance

**العربية** | [English](../VERIFICATION.md)

يسجّل هذا الملف ما نُفِّذ على نسخة العمل هذه وما أنتجه. ولا يظهر أمر هنا إلا
بعد تشغيله. وتُدرج الفحوص التي تحتاج عتادًا أو نظام تشغيل غير متوفر في هذه
البيئة منفصلة، ولا تُحتسب ناجحة.

## البيئة

- Linux x86-64.
- OpenJDK 17.0.21.1 في `JAVA_HOME`.
- Gradle 9.6.0 من غلاف المستودع.
- Android SDK platform 36 وBuild Tools 36.0.0 وplatform-tools 37.0.3، مثبّتة
  بأدوات سطر الأوامر.
- AGP 9.5.2 مع Kotlin المضمّن 2.2.10، وCompose BOM 2026.11.01 مع تحليل
  الإصدارات المتوافق مع SDK 36 في `app/build.gradle.kts`، وRoom 2.8.5
  وDataStore 1.3.0.

## اختبارات وحدة JVM

الأمر:

```sh
./gradlew --max-workers=2 :app:testDebugUnitTest --rerun-tasks
```

النتيجة: `BUILD SUCCESSFUL in 9s`، و29 مهمة نُفِّذت كلها. وتحتوي الحزمة 47
اختبارًا في سبعة أصناف، بصفر فشل وصفر خطأ وصفر تخطٍّ.

| الصنف | الاختبارات | النتيجة |
| --- | --- | --- |
| `MeasurementMappingTest` | 1 | ناجح |
| `MeasurementExporterTest` | 4 | ناجح |
| `InterimResponseTest` | 8 | ناجح |
| `LocalHttpFixtureTest` | 12 | ناجح |
| `LocalTlsFixtureTest` | 1 | ناجح |
| `RedirectBoundaryTest` | 14 | ناجح |
| `TargetParserTest` | 7 | ناجح |

تغطي حزمة JVM المنطق الذي لا يحتاج جهاز Android:

- تحليل الروابط: HTTP(S) المطلق، وسقف 2,048 وحدة، وIDN وPunycode، وIPv6 بين
  أقواس، والمنافذ، ورفض بيانات الاعتماد والجزء `#`، والرسائل الدقيقة.
- إطار HTTP على مقابس loopback حقيقية: `Content-Length`، وأجسام chunked،
  وأجسام نهاية الملف، والأجسام المقطوعة، والأجسام المتجاوزة، وأسطر الحالة غير
  الصالحة، والأطوال المتعارضة، والإطار الملتبس، وحالات `4xx`/`5xx` كقياسات
  مكتملة.
- التوقيت وتحويل الأعطال: DNS وTCP والترويسات والجسم وأول بايت والإجمالي؛
  ومهلات المراحل، ورفض الاتصال، وفشل DNS، والإلغاء.
- الاستجابات المؤقتة `1xx`: 103 ثم 200، و100 ثم 204، وعدّ عدة استجابات، وصفر
  استجابات يُبلَّغ عنه صفرًا، ورفض 101، ورفض اثنتي عشرة استجابة، وعطل الاستجابة
  المؤقتة وحدها عند نهاية الملف. ويقرأ تجهيز التوقيت الطلب قبل إرسال ترويسة
  103، فتبدأ مرحلة الترويسات قبل تأخير الخادم ويختبر التأكيد تغطية المرحلة لا
  جدولة الخيط.
- TLS: مصافحة JSSE حقيقية عبر وسيط TCP يسجّل. يصنّف المسبار شهادة غير موثوقة
  كـ `tls_certificate`، ولا يقرأ ترويسات HTTP بعد الفشل، ويرسل ClientHello يحوي
  اسم SNI المطلوب.
- إعادة التوجيه: نفس الأصل، وعبر الأصل، وترقية، وتخفيض، وغير محلولة، ورفض
  userinfo، والتحليل النسبي، والمنافذ غير الافتراضية، والمواقع غير القابلة
  للتحليل أو غير HTTP، وترويسة `Location` مكررة، وإعادة توجيه تُسجَّل رغم فشل
  الجسم.
- التصدير: مغلّف JSONL ومخططه، وتهريب CSV، وحقول إعادة التوجيه في المخطط 2،
  والتصدير الفارغ، والطوابع الزمنية بالميلي ثانية.

## بناء التصحيح وlint

الأمر:

```sh
./gradlew --max-workers=2 :app:lintDebug :app:assembleDebug --rerun-tasks
```

النتيجة: `BUILD SUCCESSFUL in 1m 20s`، و49 مهمة نُفِّذت كلها. ونجح `lintDebug`
مع `warningsAsErrors`. وAPK التصحيح هو
`app/build/outputs/apk/debug/app-debug.apk` بحجم 19,936,133 بايت.

ويبلّغ `aapt2 dump badging` عن:

```
package: name='io.resonance.observability' versionCode='1' versionName='0.1.0' compileSdkVersion='36'
minSdkVersion:'26'
targetSdkVersion:'36'
```

## بناء الإصدار

الأمر:

```sh
./gradlew --max-workers=2 :app:assembleRelease
```

النتيجة: `BUILD SUCCESSFUL in 4s`. ونُفِّذ تصغير R8 وتقليص الموارد، وأنتج
`app/build/outputs/apk/release/app-release-unsigned.apk` بحجم 1,467,274 بايت.

لا يحوي المستودع مفتاح توقيع. و`keystore.properties` غائب، فالأثر غير موقّع
بالتصميم. ويؤكد التحقق من الأثر الحالة المتوقعة:

```sh
apksigner verify --verbose app/build/outputs/apk/release/app-release-unsigned.apk
```

النتيجة: `DOES NOT VERIFY` و`ERROR: Missing META-INF/MANIFEST.MF`. وهذه نتيجة
صحيحة لـ APK غير موقّع، وليست فشل بناء. ويحتاج الإصدار الموقّع مخزن مفاتيح
المالك، ولا يُدَّعى هنا.

## الاختبارات الآلية

تحتوي حزمة الاختبارات الآلية 21 دالة `@Test` في ستة أصناف:

- `DatabaseMigrationTest`: يفتح ملف مخطط 1، ويشغّل `MIGRATION_1_2` المشحون،
  ويترك Room يتحقق من النتيجة مقابل المخطط 2 المصدَّر.
- `PersistenceIntegrationTest`: دورة المستودع وقاعدة البيانات.
- `RoomHistoryTest`: الاحتفاظ والترتيب والمسح.
- `AndroidRealProbeTest`: مسارات HTTP وTLS وإعادة التوجيه الحقيقية على جهاز.
- `AndroidTlsFixtureTest`: تصنيف TLS للمنصة على جهاز.
- `ResonanceComposeTest`: تنقّل Compose وعرض الحالة.

ولم تُشغَّل. فلا يوجد جهاز أو محاكٍ متصل بهذه البيئة:

```sh
adb devices
```

```
List of devices attached
```

ويشغّلها CI على محاكي API 36، لكن تلك النتيجة المستضافة ليست نتيجة محلية ولا
تُبلَّغ كأنها كذلك.

## iOS

لم يُبنَ عميل iOS أو يُختبر هنا. فلا يوجد macOS ولا Xcode ولا سلسلة أدوات Swift
على هذا الجهاز. وحزمة Swift المحمولة ومشروع Xcode وتطبيق SwiftUI موجودة في
`ios/`، ويعرّف `.github/workflows/ios.yml` مهمة حزمة على Linux ومهمة محاكي على
macOS. ولا ينفّذ هذا التحقق تلك المهام.

ولا يُدَّعى هنا عدد اختبارات iOS ولا نتيجة محاكٍ ولا تثبيت على جهاز ولا مصافحة
TLS ولا تصنيف فشل شهادة ولا مراجعة RTL أو Dynamic Type أو VoiceOver أو حفظ من
منتقي المستندات.

## غير متحقَّق منه

- الاختبارات الآلية على محاكٍ أو جهاز Android حقيقي.
- تثبيت على جهاز Android حقيقي وتشغيله وقياس شبكة حقيقية.
- توقيع إصدار Android. لا يوجد مخزن مفاتيح.
- بناء iOS واختباراته على المحاكي والجهاز وTLS الحقيقي.
- تأهيل Wi-Fi والخلوي وVPN وIPv6 على أجهزة فيزيائية.
- مراجعة الوصول بما يتجاوز التسميات والدلالات في المصدر.
- Macrobenchmark وBaseline Profile وأي ادعاء أداء.

## تعريفات CI

هناك سير عمل ملتزمان:

- `.github/workflows/verification.yml`: اختبارات وحدة JVM، و`lintDebug`، وAPK
  التصحيح، والاختبارات الآلية على محاكي API 36.
- `.github/workflows/ios.yml`: اختبارات حزمة Swift المحمولة على Linux، وبناء
  واختبار غير موقّع على محاكي macOS.

ملفات سير العمل جزء من المستودع. وتشغيلاتها المستضافة ليست دليلًا على النتائج
المحلية أعلاه.
