<div dir="rtl" align="right">

<p align="center"><img src="assets/negative-mark.svg" alt="Negative" width="72" height="72"></p>

# Resonance

**قياسات HTTP(S) متعمّدة وعند الطلب على Android، بمقابس (sockets) حقيقية وأعطال مصنّفة.**

[English](README.md) | **العربية**

[![Kotlin](https://img.shields.io/badge/KOTLIN-7f52ff?style=for-the-badge&logo=kotlin&logoColor=white&labelColor=1b1f27)](https://kotlinlang.org/)
[![Android](https://img.shields.io/badge/ANDROID-API%2026%2B-3ddc84?style=for-the-badge&logo=android&logoColor=0b0d10&labelColor=1b1f27)](https://developer.android.com/)
[![CI](https://github.com/Sifr-Dev/Resonance/actions/workflows/verification.yml/badge.svg)](https://github.com/Sifr-Dev/Resonance/actions/workflows/verification.yml)
[![License: MIT](https://img.shields.io/badge/LICENSE-MIT-2ea043?style=for-the-badge&labelColor=1b1f27)](LICENSE)

تمتلك Resonance هويتها من طرف إلى طرف: مشروع Gradle ومعرّف تطبيق Android ومساحة
أسماء Kotlin وقاعدة بيانات Room وملف DataStore وصيغة التصدير ومخرجات CI كلها
باسم `Resonance` / `io.resonance.observability`. لم تبقَ في الشجرة أي أسماء أو
حزم أو معرّفات `pulse` قديمة.

## نظرة عامة

Resonance تطبيق Android لقياس طلب HTTP أو HTTPS واحد في كل مرة. يحلّ اسم
المضيف عبر محلّل المنصة، ويفتح مقبس TCP حقيقيًا، وينفّذ TLS متحقَّقًا منه عندما
يقتضي المخطط ذلك، ويقرأ استجابة محدودة، ويعرض أزمنة DNS وTCP وTLS والترويسات
والجسم كلًّا على حدة. لا تحدث القياسات إلا بعد إجراء من المستخدم؛ لا استطلاع
دوري ولا تحليلات ولا مراقبة في الخلفية.

## الإمكانات الحالية

- **قياس DNS وTCP وTLS وHTTP حقيقي** مع SNI والتحقق من اسم المضيف وثقة
  المنصة. الإثبات:
  `app/src/main/java/io/resonance/observability/probe/AndroidNetworkProbe.kt`،
  `.../probe/NetworkProbe.kt`،
  `app/src/test/.../probe/LocalTlsFixtureTest.kt`.
- **حدود أعطال مصنّفة** لأعطال DNS والاتصال والشهادة والبروتوكول والمهلة وحد
  الجسم؛ وحالة HTTP 4xx/5xx قياس مكتمل. الإثبات: `NetworkProbe.kt`؛
  `app/src/test/.../probe/LocalHttpFixtureTest.kt`.
- **قراءات جسم محدودة** بسقف 64 KiB دون حفظ الحمولة. الإثبات:
  `NetworkProbe.readBody`؛ `LocalHttpFixtureTest`
  (`declared oversized body fails before reading body`،
  `chunked body larger than limit fails`).
- **معالجة الاستجابات المؤقتة 1xx**: تُستهلك `100 Continue` و`103 Early
  Hints` حتى الحالة النهائية، وتُعدّ، وتُضمَّن في زمن الترويسات؛ و`101`
  والاستجابات المؤقتة غير المحدودة أعطال بروتوكول مصنّفة.
  الإثبات: `app/src/test/.../probe/InterimResponseTest.kt` (8 حالات).
- **تصنيف إعادة التوجيه دون اتباعها**: يُختصر أول `Location` إلى
  `scheme://authority` ويُصنَّف same-origin أو cross-origin أو upgrade أو
  downgrade أو unresolved، فلا تُحفظ بيانات اعتماد ولا مسارات.
  الإثبات: `.../probe/RedirectClassifier.kt`،
  `app/src/test/.../probe/RedirectBoundaryTest.kt`.
- **إلغاء محاولة نشطة** دون تخزينها. الإثبات:
  `NetworkProbe.closeActiveSocket`؛ `LocalHttpFixtureTest`
  (`cancelled blocked body is not converted to failure`).
- **سجل محلي وتصدير**: يحتفظ Room بما يصل إلى 2,000 محاولة؛ ويجري تصدير JSONL
  وCSV مُصدَّرين عبر منتقي مستندات Android.
  الإثبات: `.../data/MeasurementDao.kt`، `.../data/HistoryRepository.kt`،
  `.../export/MeasurementExporter.kt`،
  `app/src/test/.../export/MeasurementExporterTest.kt`.
- **لا نسخ احتياطي للقياسات أو الإعدادات**؛ يستثني النسخ كلا المخزنين.
  الإثبات: `app/src/main/res/xml/backup_rules.xml`،
  `app/src/main/res/xml/data_extraction_rules.xml`.

## التثبيت والإعداد

المتطلبات: JDK 17 كخط أساس توافق معلن، ومنصة Android SDK 36 وأدوات بناء 36.
اضبط `ANDROID_HOME` / `ANDROID_SDK_ROOT` أو استخدم `local.properties`. يوفّر
المستودع غلاف Gradle.

```sh
git clone https://github.com/Sifr-Dev/Resonance.git
cd Resonance
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk
export ANDROID_HOME=/path/to/android-sdk
export ANDROID_SDK_ROOT="$ANDROID_HOME"
```

مثال `local.properties`:

```properties
sdk.dir=/path/to/android-sdk
```

## البدء السريع

```sh
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug --max-workers=2
# With a booted API 26+ emulator or device:
./gradlew :app:connectedDebugAndroidTest --max-workers=2
```

يُكتب APK التصحيح في `app/build/outputs/apk/debug/app-debug.apk`. لا تُضمَّن أي
بيانات توقيع إصدار؛ وبدون `keystore.properties` ينتج بناء الإصدار ملفًا غير
موقّع.

## الاستخدام

1. شغّل التطبيق وأدخل عنوانًا مطلقًا بصيغة `http://` أو `https://`.
2. اضغط زر القياس. تُعرض النتيجة والحالات المرحلية كلًّا على حدة.
3. تظهر المحاولة في السجل المحلي، ويمكنك تصدير السجل بصيغة JSONL أو CSV عبر
   منتقي المستندات.

لا تُتبع إعادة التوجيه: تُسجَّل الاستجابة 3xx كقياس مكتمل مع تصنيف الحد الذي
توقّف عنده الطلب. ولا تُحفظ أجسام الاستجابات أو الكوكيز أو الترويسات أو أسرار
TLS إطلاقًا.

## دلالات القياس والتنفيذ

1. يقبل `TargetParser` عناوين HTTP(S) مطلقة فقط، ويحدّ الطول بـ 2,048 حرفًا،
   ويتحقق من authority والمنفذ، ويطبّع أسماء DNS عبر IDN، ويدعم IPv6 بين
   أقواس، ويرفض userinfo والـ fragments والمسافات والمدخلات المشوّهة. لا تُقبل
   بيانات اعتماد في URL ولا تُحفظ.
2. يستخدم `SystemResolver` واجهة Android `DnsResolver` على API 29+ (سجلات A
   وAAAA عبر ذاكرة/محلّل النظام)، و`InetAddress.getAllByName` كبديل مُعلَّم على
   API 26–28. العناوين الرقمية تتجاوز DNS.
3. يختار `NetworkProbe` أول عنوان مُعاد، ويقيس `Socket.connect` الحقيقي، ويغلّف
   الاتصال المقيس في `SSLSocket` من المنصة لـ HTTPS. تمرير المضيف إلى مصنع
   المقبس يفعّل SNI. يتحقق مدير ثقة المنصة من السلسلة، ثم يتحقق
   `HttpsURLConnection.getDefaultHostnameVerifier()` من هوية الطرف. لا يوجد
   مدير ثقة شامل ولا تعطيل لفحص الشهادات ولا سياسة أسماء مضيفين متسامحة.
4. طلب GET واحد بـ HTTP/1.0 أو HTTP/1.1 يطلب المسار والاستعلام بدقة مع ترميز
   identity و`Connection: close`. لا يُعرض ALPN. تُسجَّل إعادة التوجيه كاستجابة
   HTTP مكتملة ولا تُتبع. حالة HTTP 4xx/5xx قياس شبكة ناجح؛ وأعطال
   النقل/TLS/البروتوكول أعطال.
5. لقراءة الترويسات والجسم حدود زمنية وبايتية. الترويسات بسقف 32 KiB؛
   والأجسام بسقف 64 KiB وتُهمَل أثناء العدّ. تُدعم `Content-Length` ونهاية
   الملف (EOF) والترميز chunked. تُرفض الأُطر غير الصالحة أو الملتبسة. موعد
   نهائي إجمالي مدته 45 ثانية يحدّ القياس كله.
6. تُستهلك الاستجابات المؤقتة 1xx حتى تصل الحالة النهائية، فتُسجَّل `103 Early
   Hints` أو `100 Continue` قبل `200 OK` كـ HTTP 200 مع `interimResponses`
   مساويًا لعدد الترويسات المؤقتة المتجاوَزة. تُخزَّن الحالة النهائية فقط؛ ويمتد
   زمن مرحلة الترويسات على التبادل المؤقت كله لأنه الانتظار الذي اختبره
   المستخدم. `101 Switching Protocols` عطل `HTTP_PROTOCOL` مصنّف (لا يرقّي
   المسبار الاتصال أبدًا)، والاستجابات المؤقتة التي تتجاوز
   `ProbeConfig.maxInterimResponses` (الافتراضي 8) عطل `HTTP_PROTOCOL` أيضًا
   بدل قراءة غير محدودة. الاستجابة المؤقتة وحدها التي تنتهي بـ EOF عطل
   `HTTP_FAILURE`، وليست قياس "HTTP 103" مكتملًا.
7. لا تُتبع إعادة التوجيه أبدًا. يسجّل `RedirectClassifier` الحد الذي توقّف
   عنده القياس من أول ترويسة `Location`: `same_origin` أو `cross_origin` أو
   `upgrade` (من http إلى https) أو `downgrade` (من https إلى http) أو
   `unresolved` (غائبة، أو نسبية تتجاوز أصل الموقع، أو ليست HTTP(S)، أو غير
   قابلة للتحليل، أو تحمل userinfo). يُحتفظ بـ `scheme://authority` فقط؛
   ويُسقَط المسار والاستعلام والـ fragment وبيانات الاعتماد كي لا تُحفظ رموز
   إعادة التوجيه. يُحسب التصنيف عند الترويسة، فاستجابة 3xx يفشل جسمها لاحقًا
   تظل تبلّغ عن وجهتها.
8. تستخدم كل مرحلة مكتملة `SystemClock.elapsedRealtimeNanos()`. أزمنة المراحل
   لا تتداخل وتستثني المراحل التالية. ينتهي زمن الترويسات بعد فاصل الترويسات؛
   ويبدأ زمن الجسم بعده. يُقاس أول بايت استجابة من بداية المسبار. ويشمل
   الإجمالي DNS وTCP وTLS الاختياري وكتابة الطلب والترويسات واستهلاك الجسم
   المحدود.
9. الإلغاء يغلق المقبس النشط ويُمرّر `CancellationException`. لا تُخزَّن
   المحاولات الملغاة. على API 26–28 يكون إلغاء المحلّل القديم تعاونيًا فقط؛
   وعلى API 29+ يُستخدم `CancellationSignal`. الإلغاء أثناء I/O المحجوب يغلق
   المقبس؛ ويجب ألّا يُفسَّر خروج التطبيق كقياس مكتمل.

العنوان الأول المحلول اختيار مقصود وواضح النطاق — وليس Happy Eyeballs ولا
تجميع اتصالات المتصفح ولا تشخيص شبكة ولا ICMP ولا وصولًا عبر كل عائلات
العناوين. سلوك Wi-Fi والخلوي وVPN وIPv6 لا يزال يحتاج تأهيلًا على أجهزة
حقيقية.

## البنية

```text
app/src/main/java/io/resonance/observability
  probe/NetworkProbe.kt          staged DNS/TCP/TLS/HTTP measurement engine
  probe/AndroidNetworkProbe.kt   platform resolver, sockets and trust wiring
  probe/RedirectClassifier.kt    redirect boundary reduction
  probe/Measurement.kt           result model and typed outcomes
  data/                          Room database, DAO, history and settings
  export/MeasurementExporter.kt  versioned JSONL and CSV export
  ui/                            Compose screen and view model
app/src/test                     JVM unit and loopback fixture tests
app/src/androidTest              Room, TLS, probe and Compose device tests
docs/                            architecture, verification and engineering log
```

## مرجع الإعدادات وصيغة البيانات

### `ProbeConfig` (القيم الافتراضية)

| الحقل | الافتراضي | المعنى |
| --- | --- | --- |
| `dnsTimeoutMillis` | 8,000 | مهلة حلّ الاسم |
| `connectTimeoutMillis` | 8,000 | مهلة اتصال TCP |
| `tlsTimeoutMillis` | 10,000 | مهلة المصافحة |
| `headersTimeoutMillis` | 15,000 | مهلة قراءة الترويسات |
| `bodyTimeoutMillis` | 10,000 | مهلة قراءة الجسم |
| `totalTimeoutMillis` | 45,000 | المهلة الإجمالية |
| `maxBodyBytes` | 65,536 | سقف الجسم (64 KiB) |
| `maxHeaderBytes` | 32,768 | سقف الترويسات (32 KiB) |
| `maxInterimResponses` | 8 | أقصى عدد استجابات 1xx مؤقتة |

### أنواع الأعطال

`dns_failure`، `dns_timeout`، `tcp_failure`، `tcp_timeout`، `tls_failure`،
`tls_certificate`، `tls_timeout`، `http_failure`، `http_protocol`،
`http_timeout`، `body_too_large`، `body_timeout`، `body_failure`،
`total_timeout`.

### أنواع إعادة التوجيه

`same_origin`، `cross_origin`، `downgrade`، `upgrade`، `unresolved`.

### التخزين والتصدير

- قاعدة Room بالمخطط 2، مع `MIGRATION_1_2` يشحَن ويضيف أعمدة
  `interimResponses` و`redirectTarget` و`redirectKind` القابلة للقيمة الفارغة
  فقط، فتحتفظ الصفوف القديمة بقيمة null صادقة بدل قيمة مُعاد تعبئتها.
- يحتفظ Room بأحدث 2,000 محاولة؛ وتُقلَّم الصفوف الأقدم.
- DataStore يخزّن آخر هدف مُطبَّع فقط.
- JSONL يحمل مغلّف `{"format":"resonance.measurements","version":2,...}` ثم
  سجلًا لكل قياس مع `schema_version`. وCSV يحوي عمود `schema_version`.
  المخطط 2 تغيير إضافي محض عن 1: ثلاثة حقول جديدة، دون إعادة تسمية أو تغيير
  نوع أي عمود.

## التحقق

نُفِّذ في 2026-11-28 على Linux x86-64 مع غلاف Gradle في المستودع وAndroid SDK
36:

```sh
./gradlew --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

النتيجة المرصودة: `BUILD SUCCESSFUL`؛ **47 اختبار وحدة، 0 فشل، 0 خطأ، 0
تخطٍّ**؛ نجاح `lintDebug`؛ تجميع `app-debug.apk`.

لم تُشغَّل الاختبارات الآلية (instrumented) على محطة العمل تلك (لم يُستخدم
محاكٍ مُقلع). لكنها تعمل في CI: تشغيل سير العمل
[46269556080](https://github.com/Sifr-Dev/Resonance/actions/runs/46269556080)
على الالتزام `07d72d5` نجح في الوظيفتين — اختبارات وحدة JVM و`lintDebug`
و`assembleDebug` في واحدة، و`connectedDebugAndroidTest` على محاكٍ API 36 في
الأخرى — ورفع أثر `resonance-debug-apk`. ويسجّل المستودع أيضًا تشغيل محاكٍ
محليًا سابقًا على API 36 في [docs/VERIFICATION.md](docs/VERIFICATION.md)
  (والنسخة العربية: [docs/ar/VERIFICATION.md](docs/ar/VERIFICATION.md)).

## استكشاف الأخطاء وإصلاحها

- **`SDK location not found`**: اضبط `ANDROID_HOME` / `ANDROID_SDK_ROOT` أو
  اكتب `sdk.dir` في `local.properties`.
- **فشل التجميع بسبب إصدار Java**: استخدم JDK 17. المشروع يستهدف بايت كود
  Java 17، و`JAVA_HOME` الافتراضي على بعض الأنظمة قد يكون أحدث.
- **`Unsupported class file major version`**: عرّف `JAVA_HOME` صراحةً:
  `JAVA_HOME=/usr/lib/jvm/java-17-openjdk ./gradlew ...`.
- **فشل `lintDebug`**: سياسة الـ lint هنا `warningsAsErrors`؛ عالج التحذير بدل
  تعطيل الفحص.
- **فشل اختبار جهاز `connectedDebugAndroidTest`**: يحتاج محاكيًا أو جهازًا
  مُقلعًا على API 26+. تحقّق بـ `adb devices`.
- **`NXDOMAIN` أو فشل DNS لـ `localhost`**: محلّل Android عبر الشبكة لا يقرأ
  `/etc/hosts`؛ استخدم عنوان loopback رقميًا في الاختبارات المحلية.
- **بناء إصدار غير موقّع**: هذا سلوك متوقّع عند غياب `keystore.properties`؛
  لا تُلتزم أي أسرار توقيع.
- **PDF/CSV مقطوع عند التصدير**: التصدير متدفّق إلى منتقي المستندات؛ تأكّد من
  اكتمال وجهة SAf ومساحتها.

## القياسات

لا توجد قياسات أداء منشورة. يعرض التطبيق أزمنة قياس واحد يُشغّله المستخدم؛ وليس
قياسًا لإنتاجية أو تأهيل شبكة.

## القيود

- يُجرَّب عنوان محلول واحد فقط؛ لا Happy Eyeballs ولا تراجع متعدد العناوين.
- تُصنَّف عمليات إعادة التوجيه ولا تُتبع.
- HTTP/1.0 وHTTP/1.1 فقط؛ ALPN وHTTP/2 غير منفّذين.
- يُهمَل جسم الاستجابة بعد 64 KiB ولا يُحفظ أبدًا.
- هذا ليس اختبار وصول متصفح، ولا ping ICMP، ولا قياسًا لجودة Wi-Fi أو الشبكة
  الخلوية أو VPN الفيزيائية.
- لا مراقبة خلفية ولا فحوص مجدولة ولا تحليلات ولا مزامنة سحابية.
- التغطية الآلية تعتمد على محاكٍ/جهاز ولم تُنفَّذ في التحقق المحلي أعلاه.
- يحتفظ Room بـ 2,000 محاولة كحد أقصى؛ وتُقلَّم الصفوف الأقدم.

## خارطة الطريق (غير منفّذة)

- تسابق اتصال متعدد العناوين بترتيب موثّق.
- دعم HTTP/2 وALPN.
- قياسات مجدولة اختيارية بقيود أمامية صريحة.
- عروض اتجاهات مجمّعة على السجل المحلي.
- مخططات تصدير إضافية واستيراد.
- تأهيل الشبكات الفيزيائية.

## تطبيق iOS الأصلي

يحتوي `ios/` على تطبيق SwiftUI أصلي بعقد القياس نفسه: حزم Swift للدومين
والبيانات والسمة، ونقل TCP حقيقي عبر POSIX، وTLS عبر SecureTransport مع ثقة
النظام والتحقق من اسم المضيف، وسجل محلي محدود، وتصدير JSONL/CSV عبر منتقي
المستندات. لا توجد قياسات تجريبية؛ الحالات الفارغة والتشغيل والنجاح والفشل
مدفوعة بالمحرك الحقيقي.

```sh
swift test --package-path ios
xcodebuild -project ios/Resonance.xcodeproj -scheme Resonance \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO test
```

راجع [docs/IOS_PARITY.md](docs/IOS_PARITY.md) و
[docs/ar/IOS_PARITY.md](docs/ar/IOS_PARITY.md)، وسجل التحقق الفعلي في
[docs/IOS_VERIFICATION.md](docs/IOS_VERIFICATION.md).

## الترخيص

MIT؛ راجع [LICENSE](LICENSE).

---

[English README](README.md) · [Negative](https://github.com/Sifr-Dev)

</div>
