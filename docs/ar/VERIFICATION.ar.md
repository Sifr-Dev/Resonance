# دليل التحقق في Resonance

سُجّل في 2025-01-06 على محطة عمل الهندسة. كل أمر أدناه نُفِّذ فعليًا؛ والنتائج
منسوخة من مخرجات Gradle الحقيقية، لا متوقّعة.

**العربية** | [English](../VERIFICATION.md)

## البيئة

- JDK 17 (هدف سلسلة أدوات Gradle)، وGradle 9.6.0 عبر غلاف المستودع.
- Android SDK: platform 36، وbuild-tools 36.0.0، وplatform-tools 37.0.3.
- AGP 9.5.2 مع Kotlin المضمّن 2.2.10، وCompose BOM 2026.11.01 مع تجاوزات
  الإصدار الموثّقة المتوافقة مع SDK 36 في `app/build.gradle.kts`.
- المضيف: AMD Ryzen 7 7435HS، ذاكرة 16 GiB، Linux 7.3.4، ذاكرة Gradle مؤقتة
  دون اتصال.

## اختبارات وحدة JVM

```sh
./gradlew :app:testDebugUnitTest --offline
```

النتيجة: `BUILD SUCCESSFUL`، 24 اختبارًا، 0 فشل، 0 خطأ.

تغطية هذه الحزمة:

- `NetworkProbeTest` — أزمنة مراحل DNS/TCP/TLS/الترويسات/الجسم وتحويل الأعطال
  المصنّفة مقابل تجهيزات داخل العملية.
- `LocalTlsFixtureTest` — مصافحة JSSE حقيقية عبر وسيط TCP يسجّل. يجب أن يصنّف
  المسبار شهادة غير موثوقة كـ `TLS_CERTIFICATE`، وألّا يقرأ ترويسات HTTP، ويجب
  أن يكون ClientHello الملتقط سجل مصافحة يحوي SNI للمضيف المطلوب المنقّط.
- `LocalHttpFixtureTest` — قراءات جسم محدودة، ومعالجة `Content-Length`، وتوقيت
  أول بايت.
- عقود `TargetParser` / `Measurement` / `MeasurementExporter`.
- سلوك Room DAO والمستودع تحت JVM (بلا Robolectric، باستخدام مشغّل الاختبارات
  الآلية فقط لأجنحة Android الخاصة).

اكتُشف عيبان بهذه الاختبارات وأُصلحا بدل كتمهما:

1. أعادت `NetworkProbe.measure` النوع `Any` لأن `return@withContext` جعل
   `dispose()` لمقبض الإلغاء غير قابل للوصول، فصار التعبير الأخير في اللامدا
   هو `Unit`. كما كان مسار النجاح يسرّب معالج الإكمال. أُعيدت الصياغة إلى قيمة
   `result` واحدة مصنّفة مع `dispose()` على كل مسار.
2. كان تجهيز TLS يقرأ بايتات المصافحة من تيار إدخال `SSLSocket`، وهذا ينفّذ
   المصافحة نفسها بدل كشف السجلات. استُبدل بوسيط TCP يسجّل أول سجل TLS
   ويمرّه حرفيًا إلى خادم JSSE حقيقي، فصار التأكيد يختبر المسبار لا سوء فهم
   التجهيز لـ JSSE.

## APK تصحيح

```sh
./gradlew :app:assembleDebug --offline
```

النتيجة: `BUILD SUCCESSFUL`؛
`app/build/outputs/apk/debug/app-debug.apk` (19,963,046 بايت) مع
`output-metadata.json`.

## الاختبارات الآلية (محاكي API 36 x86_64، KVM محلي)

```sh
./gradlew :app:connectedDebugAndroidTest
```

النتيجة: `BUILD SUCCESSFUL`، 16 اختبارًا، 0 فشل، 0 خطأ.

تعمل الحزمة على محاكٍ API 36 مُقلع وتغطّي ثبات Room، والاحتفاظ والمسح الذريين،
والمسبار الحقيقي مقابل خوادم TCP/TLS محلية، ومحلّل المنصة، وتنقّل/عرض Compose.
اكتُشفت ثلاثة إخفاقات في التشغيل الأول وأُصلحت:

1. يمنح Room معرّفًا بديلًا (surrogate)؛ صار تأكيد دورة الثبات يقارن الحمولة
   المقيسة بالمعرّف المحفوظ.
2. `DnsResolver` في Android محلّل شبكة ولا يخدم `/etc/hosts`، لذا يكون
   `localhost` هو NXDOMAIN على المحاكي. صار اختبار المحلّل يؤكد معالجة
   loopback الرقمية والفشل المصنّف لاسم `*.invalid` مضمون عدم الوجود.
3. يسمح `createComposeRule` بـ `setContent` واحد لكل اختبار؛ فُصلت تأكيدات عرض
   النجاح والفشل إلى اختبارين.

## بناء الإصدار (0.1.0)

```sh
./gradlew :app:assembleRelease :app:bundleRelease
```

النتيجة: `BUILD SUCCESSFUL`. تصغير R8 مع تقليص الموارد؛ وإنتاج APK موقّع
(1,479,542 بايت) وAAB. ينجح `apksigner verify` بصرامة؛ وبصمة SHA-256 لشهادة
الموقّع
`81228a3437dce094721b78842a2f373ed718219c27c5b8a04f9b05b5d9d3c8bf`.
مخزن المفاتيح مفتاح محلي مولّد للمشروع (PKCS12، RSA-4096)؛ ويقرأه البناء عبر
`keystore.properties` المستثنى من git، وينتج أثرًا غير موقّع عند غيابه، فلا
يحتاج CI إلى السر أبدًا.

### التحقق من الإصدار على جهاز

ثُبِّت APK الإصدار الموقّع على محاكي API 36 (`adb install -r`، `Success`)،
وشُغِّل (`pidof` حيّ، ولا FATAL في logcat)، وقِيد خلال قياس حقيقي واحد مقابل
خادم HTTP محلي مربوط على المضيف ومُوصَل عبر اسم المحاكي `10.0.2.2:8901`.
عرضت الواجهة `HTTP 200`، الإجمالي 1028.6 ms، مع أزمنة المراحل `dns 0.1 ms`،
`tcp 527.6 ms`، `http_headers 499.6 ms`، `http_body 0.4 ms`، والعنوان
المحلول. هذا مسار قياس DNS/TCP/HTTP حقيقي نفّذه ملف الإصدار، لا بيانات عيّنة.

## تغيير موثوقية التشخيص (2025-01-06)

الفرع `product/diagnostics-reliability`. اكتُشف عيبان حقيقيان بقراءة التنفيذ
مقابل عقده الموثّق، ثم أُصلحا بتجهيزات loopback.

### العيب 1 — تسجيل 1xx المؤقتة كحالة نهائية

كان `readResponseHead` يعامل أول ترويسة كنهائية. فخادم يرسل `103 Early Hints`
(أو `100 Continue`) قبل `200 OK` كان ينتج قياسًا **ناجحًا** مكتملًا بـ
`responseCode = 103` و`bodyBytes = 0`، لأن `hasBody` تكون false لـ 1xx. ولم
تكن الحالة المسجّلة هي الحالة التي أجاب بها الخادم أخيرًا. وكانت
`docs/ARCHITECTURE.md` تدّعي رفض 1xx "كمدخل بروتوكول غير مدعوم"؛ لكن الكود
يقبله.

الإصلاح: تُستهلك ترويسات 1xx المؤقتة حتى تصل الحالة النهائية، ويُخزَّن العدد
في `interimResponses`، ويمتد زمن مرحلة الترويسات على التبادل المؤقت كله.
أصبح `101 Switching Protocols`، وأكثر من `ProbeConfig.maxInterimResponses`
(8) ترويسات مؤقتة، والاستجابة المؤقتة وحدها ثم EOF أعطالًا مصنّفة بدل نجاحات.

### العيب 2 — حد أمان إعادة التوجيه غير مرئي

لا تُتبع عمليات إعادة التوجيه عمدًا، لكن لم يكن شيئًا يسجّل ما أشار إليه
الخادم. فإعادة توجيه `301` إلى `http://...` من أصل `https://` — تخفيض TLS —
كانت تُخزَّن كنجاح عادي دون أي إشارة إلى العبور.

الإصلاح: يختصر `RedirectClassifier` أول ترويسة `Location` إلى
`scheme://authority` ويصنّف العبور كـ `same_origin` أو `cross_origin` أو
`upgrade` أو `downgrade` أو `unresolved`. ويُسقَط المسار والاستعلام والـ
fragment وuserinfo، فلا تُحفظ رموز إعادة التوجيه وبيانات الاعتماد. ويحدث
التصنيف عند الترويسة، فاستجابة 3xx يفشل قراءة جسمها تظل تبلّغ عن وجهتها.

### الاختبارات المضافة

`InterimResponseTest` (JVM، `ServerSocket` loopback حقيقي): 103 ثم 200، و100
ثم 204، وثلاث استجابات مؤقتة تُعدّ بالترتيب، وصفر استجابات مؤقتة يُبلَّغ عنه 0
لا null، و101 مرفوض كـ `HTTP_PROTOCOL`، و12 استجابة مؤقتة مرفوضة، والاستجابة
المؤقتة وحدها ثم EOF كـ `HTTP_FAILURE`، وزمن الترويسات يغطّي انتظارًا مؤقتًا
مدته 150 ms (بحقن `System.nanoTime()` لأن بديل اختبار وحدة JVM لـ
`android.os.SystemClock` يعيد 0 في كل نداء).

`RedirectBoundaryTest` (JVM، `ServerSocket` loopback حقيقي): `Location` نسبية
بنفس الأصل، وأخرى عبر الأصل مع رمز في الاستعلام (مع التأكيد أن الرمز لا يصل
أبدًا إلى `redirectTarget`)، وتخفيض من https إلى http، وعبور من https إلى
https، ورفض userinfo، وتحليل نسبي، ومنافذ غير افتراضية، ومواقع غير HTTP(S) أو
غير قابلة للتحليل أو تحقن CRLF، وحالات غير إعادة توجيه، و3xx بلا `Location`،
وإعادة توجيه تُسجَّل رغم فشل الجسم، وترويسات `Location` متكررة لا تعيد كتابة
الحد.

`DatabaseMigrationTest` (آلي): يفتح ملف مخطط 1 حقيقيًا، ويشغّل
`MIGRATION_1_2` المشحون، ويترك `runMigrationsAndValidate` من Room نفسه يقارن
النتيجة بمخطط 2 المصدَّر؛ ويؤكد أن الصفوف القائمة تحتفظ بـ null للأعمدة
الجديدة بدل قيمة مُعاد تعبئتها.

اكتسب `AndroidRealProbeTest` تغطية وقت تشغيل على الجهاز لمسار 103-ثم-200
ولإعادة توجيه عبر الأصل تُسجَّل دون اتباع.

واكتسب `MeasurementExporterTest` تأكيد مخطط 2 بأن إعادة التوجيه تصدّر أصلها
المُنقّى في JSONL وCSV معًا.

## غير متحقَّق منه بعد (صريح)

- توقيع الإصدار: لم يُقدَّم مفتاح إصدار. تحتاج أثر الإصدار إلى مخزن مفاتيح
  المالك؛ ولا تُختلق هوية توقيع.
- وحدتا Macrobenchmark وBaseline Profile ليستا جزءًا من هذه المرحلة.

## الانتقال إلى هوية Resonance (2025-01-06)

أُعيدت تسمية المشروع من `Pulse` إلى `Resonance` دون اسم توافق. وانتقلت كل
معرّفات المنتج معًا:

| السطح | قبل | بعد |
| --- | --- | --- |
| مشروع Gradle الجذري | `Pulse` | `Resonance` |
| `applicationId` / `namespace` في Android | `io.pulse.observability` | `io.resonance.observability` |
| مسار حزمة Kotlin | `io/pulse/observability` | `io/resonance/observability` |
| صنف `Application` | `PulseApplication` | `ResonanceApplication` |
| صنف قاعدة Room | `PulseDatabase` | `ResonanceDatabase` |
| مجلد مخطط Room المصدَّر | `io.pulse.observability.data.PulseDatabase` | `io.resonance.observability.data.ResonanceDatabase` |
| ملف قاعدة Room | `pulse.db` | `resonance.db` |
| ملف DataStore | `pulse_settings` | `resonance_settings` |
| صيغة مغلّف التصدير | `pulse.measurements` | `resonance.measurements` |
| بادئة ملف التصدير | `pulse-` | `resonance-` |
| رمز `User-Agent` في HTTP | `Pulse/0.1` | `Resonance/0.1` |
| خيط عمل المحلّل | `pulse-dns` | `resonance-dns` |
| جذر/حالة/سمة Compose | `PulseApp`، `PulseUiState`، `Theme.Pulse` | `ResonanceApp`، `ResonanceUiState`، `Theme.Resonance` |
| مخرجات CI | `pulse-debug-apk`، `pulse-unit-test-results`، `pulse-instrumented-results` | `resonance-*` |

ولأن معرّف التطبيق تغيّر، فالتسمية الجديدة هوية تثبيت جديدة وليست ترقية في
المكان؛ ولا يُرحَّل تثبيت `io.pulse.observability` السابق وملفه `pulse.db`
بالتصميم، ولا يقرأ أي مسار كود الأسماء القديمة.

### إعادة التحقق

```sh
JAVA_HOME=/usr/lib/jvm/java-17-openjdk \
ANDROID_HOME=<android-sdk> ANDROID_SDK_ROOT=<android-sdk> \
./gradlew --offline --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

النتيجة: `BUILD SUCCESSFUL in 1m 29s`، 56 مهمة. 47 اختبار وحدة JVM عبر 7
حزم، 0 فشل، 0 خطأ، 0 تخطٍّ. نجح `lintDebug` مع `warningsAsErrors`. وجُمِّع
`app/build/outputs/apk/debug/app-debug.apk` (19,936,133 بايت)؛ ويبلّغ
`aapt2 dump badging` عن `package: name='io.resonance.observability'` و
`application-label:'Resonance'`.
