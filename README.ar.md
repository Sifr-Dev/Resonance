<div dir="rtl" align="right">

<p align="center"><img src="assets/brand/product.svg" alt="Resonance" width="64" height="64"></p>

# Resonance

[English](README.md) | **العربية**

[![Kotlin](https://img.shields.io/badge/KOTLIN-7f52ff?style=for-the-badge&logo=kotlin&logoColor=white&labelColor=1b1f27)](https://kotlinlang.org/)
[![Android](https://img.shields.io/badge/ANDROID-API%2026%2B-3ddc84?style=for-the-badge&logo=android&logoColor=0b0d10&labelColor=1b1f27)](https://developer.android.com/)
[![Swift](https://img.shields.io/badge/SWIFT-5-F05138?style=for-the-badge&logo=swift&logoColor=white&labelColor=1b1f27)](https://swift.org/)
[![iOS](https://img.shields.io/badge/iOS-17%2B-000000?style=for-the-badge&logo=apple&logoColor=white&labelColor=1b1f27)](https://developer.apple.com/ios/)
[![CI](https://img.shields.io/github/actions/workflow/status/Sifr-Dev/Resonance/verification.yml?branch=main&style=for-the-badge&label=CI&labelColor=1b1f27)](https://github.com/Sifr-Dev/Resonance/actions/workflows/verification.yml)
[![iOS CI](https://img.shields.io/github/actions/workflow/status/Sifr-Dev/Resonance/ios.yml?branch=main&style=for-the-badge&label=iOS%20CI&labelColor=1b1f27)](https://github.com/Sifr-Dev/Resonance/actions/workflows/ios.yml)
[![License: MIT](https://img.shields.io/badge/LICENSE-MIT-2ea043?style=for-the-badge&labelColor=1b1f27)](LICENSE)

يقيس Resonance طلب HTTP أو HTTPS واحدًا في كل مرة على Android وiOS. يحل اسم
المضيف عبر محلّل النظام، ويفتح مقبس TCP جديدًا إلى أول عنوان يعيده المحلّل،
وينفّذ مصافحة TLS متحقَّقًا منها عند استخدام HTTPS، ويكتب طلب `GET` واحدًا،
ويقرأ استجابة محدودة، ثم يعرض زمن DNS وTCP وTLS والترويسات والجسم كلًّا على
حدة. تنتهي كل محاولة إما بقياس مكتمل أو بعطل مصنّف يحدد المرحلة التي فشلت
وزمن تلك المرحلة.

لا يقيس التطبيق شيئًا إلا عند الضغط على زر القياس. لا استطلاع دوري، ولا مراقبة
في الخلفية، ولا قياس عن بُعد، ولا اتصال شبكي عند بدء التشغيل.

## متطلبات المنصة

| | Android | iOS |
| --- | --- | --- |
| أدنى إصدار | Android 8.0، المستوى 26 | iOS 17 |
| الواجهة | Kotlin وJetpack Compose | SwiftUI |
| السجل المحلي | Room، أحدث 2,000 صف | ملف JSON، أحدث 2,000 صف |
| سلسلة البناء | JDK 17، Android SDK 36، Build Tools 36.0.0 | Xcode 16 أو أحدث، Swift 6.1، iOS SDK 17 |

يستخدم تطبيق Android `minSdk 26` و`targetSdk 36` و`compileSdk 36`. وتطبيق iOS
حزمة Swift ومشروع Xcode ملتزم في المستودع. يشترك التطبيقان في عقد القياس نفسه
وفي أسماء المراحل والأنواع السلكية نفسها.

## ما الذي يقيسه

كل تشغيل ينفّذ طلبًا واحدًا فقط:

| القياس | ما تتضمنه العينة |
| --- | --- |
| DNS | نداء محلّل المنصة لاسم المضيف. العناوين الرقمية تتجاوز DNS. يسأل Android عن سجلي A وAAAA، ويستخدم iOS `getaddrinfo`. |
| TCP | عملية `connect` إلى أول عنوان يعيده المحلّل. محاولة واحدة، دون تسابق بين العناوين. |
| TLS | مصافحة TLS والتحقق من الشهادة عند HTTPS، بما في ذلك SNI والتحقق من اسم المضيف. لا توجد مرحلة TLS في HTTP العادي. |
| الطلب والترويسات | انتظار وقراءة كل ترويسات الاستجابة حتى الحالة النهائية. في Android تحوي مرحلة الترويسات كتابة الطلب أيضًا؛ وفي iOS تنتهي الكتابة قبل بدء تلك المرحلة. وتدخل الاستجابات المؤقتة `1xx` في المرحلة. |
| الجسم | قراءة جسم الاستجابة حتى نهايته المحددة بالإطار، أو نهاية الملف، أو سقف 64 KiB. تُعدّ البايتات ثم تُهمل. |
| أول بايت استجابة | الزمن من بداية المسبار إلى أول بايت من أول ترويسة استجابة. يشمل DNS وTCP وTLS وكتابة الطلب وانتظار الخادم، ولا يشمل الجسم. |
| الإجمالي | كامل فترة المسبار، من قبل DNS إلى ما بعد قراءة الجسم المحدودة. |

الطلب هو `HTTP/1.1` مع `Connection: close` و`Accept-Encoding: identity` ووكيل
مستخدم صغير `Resonance/0.1`. لا يعرض التطبيق ALPN، فيبقى الاتصال على
HTTP/1.1. ويقبل محلّل الاستجابة أيضًا ردود HTTP/1.0.

حالة `4xx` أو `5xx` قياس HTTP مكتمل، وليست عطل نقل. وحالة `3xx` مكتملة أيضًا:
تُصنَّف إعادة التوجيه ولا تُتبع. تُختصر أول ترويسة `Location` إلى
`scheme://authority` وتُسجَّل كـ `same_origin` أو `cross_origin` أو `upgrade` أو
`downgrade` أو `unresolved`. ويُسقَط المسار والاستعلام والجزء وبيانات الاعتماد،
فلا تدخل رموز إعادة التوجيه إلى السجل أو التصدير.

تُستهلك ترويسات `1xx` المؤقتة حتى تصل الحالة النهائية، ويُحفظ عددها في
`interim_responses`، ويغطي زمن مرحلة الترويسات التبادل المؤقت كله. وحالة
`101 Switching Protocols` عطل `http_protocol` لأن المسبار لا يرقّي الاتصال
أبدًا. وتجاوز ثماني استجابات مؤقتة، أو استجابة مؤقتة وحدها تنتهي بنهاية الملف،
عطل أيضًا وليس قياسًا مكتملًا.

## ما لا يقيسه

- رسم الصفحة أو التطبيق، أو تحميل الموارد، أو تنفيذ JavaScript.
- الإنتاجية أو فقدان الحزم أو التذبذب أو زمن ICMP أو جودة الراديو الفيزيائية.
- عائلات العناوين بالتوازي. لا يوجد Happy Eyeballs ولا تراجع بين عدة عناوين.
- HTTP/2 أو HTTP/3 أو التفاوض عبر ALPN.
- وجهات إعادة التوجيه. تُصنَّف وتُسجَّل ولا تُجلب.
- سلوك الوكيل أو بوابة الالتقاط أو إعداد VPN أو DNS-over-HTTPS. يستخدم
  التطبيق محلّل النظام ومكدس المقابس في النظام، بما في ذلك أي وكيل أو VPN
  يطبّقه نظام التشغيل.
- إعادة استخدام الاتصال أو الكوكيز أو المصادقة أو أجسام الاستجابات المخزنة.
  كل تشغيل يفتح مقبسًا جديدًا ولا يرسل بيانات اعتماد.
- القياسات المجدولة أو الخلفية. لا توجد خدمة ولا عامل دوري ولا معالج دفع ولا
  مهمة مجدولة.
- اتجاهات السجل. السجل قائمة محلية محدودة مع تصدير، وليس لوحة تحليلات.

## الأعطال المصنفة

لكل نتيجة حالة `SUCCESS` أو `FAILURE`. ويحمل العطل `failure_stage` و
`failure_code` و`failure_message` و`failed_stage_duration_ns`. تحتفظ المراحل
المكتملة قبل العطل بأزمنتها، وتُمثَّل المرحلة الفاشلة بزمنها المستقل ولا تُضاف
إلى قائمة المراحل.

| الرمز | المرحلة | المعنى |
| --- | --- | --- |
| `dns_failure` | DNS | تعذّر على المحلّل حل اسم المضيف. |
| `dns_timeout` | DNS | تجاوز حل الاسم حدّه الزمني. |
| `tcp_failure` | TCP | تعذّر إنشاء اتصال TCP. |
| `tcp_timeout` | TCP | تجاوز اتصال TCP حدّه الزمني. |
| `tls_failure` | TLS | تعذّر إنشاء الاتصال الآمن لسبب غير قرار الشهادة. |
| `tls_certificate` | TLS | سلسلة الشهادة غير موثوقة، أو الشهادة لا تطابق اسم المضيف. |
| `tls_timeout` | TLS | تجاوزت المصافحة حدّها الزمني. |
| `http_failure` | الترويسات أو الجسم | أغلق الخادم الاتصال أو حدث خطأ إدخال/إخراج في HTTP. |
| `http_protocol` | الترويسات | سطر الحالة أو الترويسات أو الإطار غير صالح أو غير مدعوم. |
| `http_timeout` | الترويسات | تجاوز انتظار ترويسات الاستجابة حدّه الزمني. |
| `body_too_large` | الجسم | الجسم المعلن أو المرصود يتجاوز سقف 64 KiB. |
| `body_timeout` | الجسم | تجاوزت قراءة الجسم حدّها الزمني. |
| `body_failure` | الجسم | انتهى الجسم قبل طوله المعلن، أو تعذّرت قراءته. |
| `total_timeout` | المرحلة الحالية | تجاوز القياس كله سقف 45 ثانية. |

مهلات المراحل ثماني ثوانٍ لـ DNS، وثمانٍ لـ TCP، وعشر لـ TLS، وخمس عشرة
للترويسات، وعشر للجسم، وخمس وأربعون للقياس كله. ويُفصل عطل الشهادة عن عطل TLS
العام لأنه يعني شيئًا مختلفًا: الخادم وصل، لكن هويته لم تُقبل.

رسالة العطل إنجليزية معيارية في السجل والتصدير، فيرى المستهلك نصًا ثابتًا.
وتوطّن واجهة iOS الرسالة بالمفتاح مع إبقاء قيمة التصدير معيارية. وتعرض واجهة
Android الرسالة المعيارية مباشرة.

## نموذج الزمن

كل الأزمنة من ساعة رتيبة (monotonic)، لا من وقت الحائط. يستخدم Android
`SystemClock.elapsedRealtimeNanos()`، ويستخدم iOS `clock_gettime(CLOCK_MONOTONIC)`.
ويُحفظ وقت الحائط فقط في `started_at_epoch_ms` لترتيب السجل وتصديره بطابع
زمني. ولا يُستخدم وقت الحائط في أي مدة.

تبدأ العينة عند بدء المسبار، قبل DNS. ولا تشمل الضغط على الزر ولا التحقق من
الرابط ولا رسم الواجهة ولا كتابة السجل أو ملف التصدير. تنتهي عند النجاح بعد
قراءة الجسم المحدودة، وعند العطل عندما ترفع المرحلة الفاشلة خطأها. لذلك يشمل
الإجمالي فراغات صغيرة بين المراحل لا تُنسب إلى أي مرحلة: إعداد المقبس، وفحص
الحالة، وتصنيف إعادة التوجيه، وتسليم الـ coroutine.

لا تتداخل أزمنة المراحل. تبدأ المرحلة قبل عملها مباشرة وتنتهي عند اكتماله.
في Android تشمل مرحلة الترويسات كتابة الطلب. وفي iOS تحدث الكتابة قبل بدء
مرحلة الترويسات مباشرة، فهي داخل الإجمالي وأول بايت استجابة وخارج
`http_headers`. وتشمل مرحلة الترويسات على المنصتين انتظار أول استجابة وقراءة
الترويسات كاملة. وتبدأ مرحلة الجسم بعد فاصل الترويسة النهائية. وفي استجابة بلا
جسم مثل `204` أو `304` تعمل مرحلة الجسم وتعيد صفر بايت.

تعرض واجهات الساعة النانوثانية، لكن أيا من المنصتين لا تعد بدقة نانوثانية.
الدقة المفيدة هي دقة ساعة المنصة مضافًا إليها زمن إيقاظ الجدولة والراديو.
تعرض الواجهة عُشرَ ميلي ثانية، ويحفظ التصدير النانوثانية، فلا يُقرَّب الرقم
مرتين. والفرق الذي يقل عن دقة الساعة ضجيج، وليس نتيجة شبكية.

تختلف أرقام الهاتف عن الحاسوب لأسباب تدخل في القياس نفسه:

- قد يكون راديو الهاتف خاملًا فيحتاج إلى إيقاظ قبل مغادرة أول حزمة. وتضيف
  موفّرات طاقة Wi-Fi وترقّب الشبكة الخلوية زمنًا لا يوجد في Ethernet.
- قد يختلف مسار الشبكة وحالة ذاكرة DNS واختيار المحلّل وذاكرة جلسة TLS ومسار
  anycast للخادم بين جهازين حتى مع العنوان نفسه.
- يختلف المعالج وسياسة الجدولة والحمل الخلفي في الهاتف عن الحاسوب، فيتغير
  زمن مصافحة TLS وتحليل الاستجابة.
- العينة الواحدة عينة واحدة. ليست مئينًا ولا متوسطًا ولا تأهيلًا للشبكة. ولا
  يُعدّ تشغيلان من جهازين مقارنة أداء.

راجع [docs/ar/ARCHITECTURE.md](docs/ar/ARCHITECTURE.md) لحدود المراحل
والبنية الكاملة.

## البناء من المصدر

المتطلبات: JDK 17، وAndroid SDK platform 36، وBuild Tools 36.0.0،
وplatform-tools. اضبط `ANDROID_HOME` أو `ANDROID_SDK_ROOT`، أو اكتب `sdk.dir`
في `local.properties`. ويوفّر غلاف Gradle الإصدار 9.6.0.

```sh
git clone https://github.com/Sifr-Dev/Resonance.git
cd Resonance
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk
export ANDROID_HOME=/path/to/android-sdk
export ANDROID_SDK_ROOT="$ANDROID_HOME"
yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" \
  "platforms;android-36" "build-tools;36.0.0" "platform-tools"
./gradlew --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

يُكتب APK التصحيح في `app/build/outputs/apk/debug/app-debug.apk`. ويُشغَّل بناء
الإصدار مع R8 وتقليص الموارد بالأمر:

```sh
./gradlew --max-workers=2 :app:assembleRelease
```

لا يوجد مفتاح توقيع ملتزم. وبدون `keystore.properties` ينتج البناء
`app-release-unsigned.apk`؛ وهذا سلوك متوقّع لا بناء فاشل.

تطبيق iOS في `ios/` على هيئة حزمة Swift محلية ومشروع `ios/Resonance.xcodeproj`
ملتزم. افتح المشروع في Xcode 16 أو أحدث، واختر مخطط `Resonance` ومحاكيًا أو
جهازًا بنظام iOS 17، ثم ابنِ. وتستهدف الوحدات المحمولة في `ResonanceCore`
و`ResonanceData` الإصدار Swift 6.1، ولها أهداف اختبار في المشروع. ولا يذكر هذا
الملف نتيجة بناء iOS: بيئة التحقق لهذا الإصدار لا تحتوي macOS ولا سلسلة أدوات
Swift.

## التحقق

نُفِّذ الأمر التالي على نسخة العمل هذه بـ JDK 17 وAndroid SDK 36:

```sh
./gradlew --max-workers=2 :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

النتيجة: `BUILD SUCCESSFUL`. شغّلت حزمة JVM سبعة وأربعين اختبارًا في سبعة
أصناف، بصفر فشل وصفر خطأ وصفر تخطٍّ. ونجح `lintDebug`، وجُمِّع
`app/build/outputs/apk/debug/app-debug.apk` بحجم 19,936,133 بايت.

الاختبارات الآلية الـ21 في `app/src/androidTest` تحتاج جهازًا أو محاكيًا
مُقلعًا، ولم تُشغَّل هنا، ولا تُحتسب ضمن السبعة والأربعين. وبناء الإصدار والأثر
غير الموقّع والأوامر الدقيقة مسجّلة في
[docs/ar/VERIFICATION.md](docs/ar/VERIFICATION.md).

## لمحة عن البنية

```text
app/src/main/java/io/resonance/observability
  probe/NetworkProbe.kt          محرك القياس المرحلي DNS/TCP/TLS/HTTP
  probe/SystemResolver.kt        ربط محلّل Android
  probe/RedirectClassifier.kt    تصنيف حد إعادة التوجيه
  probe/Measurement.kt           نموذج النتيجة والحدود والأنواع المصنفة
  data/                          قاعدة Room وDAO والسجل والإعدادات
  export/MeasurementExporter.kt  تصدير JSONL وCSV بإصدار
  ui/                            شاشة Compose ونموذج العرض
app/src/test                     اختبارات JVM وتجهيزات loopback
app/src/androidTest              اختبارات Room وTLS والمسبار وCompose
ios/Sources/ResonanceCore        التحليل وإطار HTTP والمسبار وTLS والتصدير
ios/Sources/ResonanceData        سجل JSON محدود وآخر هدف
ios/App                          شاشات SwiftUI والحالة والتوطين
docs/                            البنية والتحقق
```

## السجل المحلي والتصدير

تحتفظ المنصتان بما لا يزيد على 2,000 قياس مكتمل، الأحدث أولًا. يُخزَّن العطل
المكتمل مثل النجاح. ولا يُخزَّن الإلغاء. ولا تُكتب في السجل أجسام الاستجابات
ولا الكوكيز ولا ترويسات التخويل ولا ترويسات الطلب ولا أسرار TLS.

يستخدم Android مخطط Room 2 مع `MIGRATION_1_2` المشحون الذي يضيف فقط أعمدة
`interimResponses` و`redirectTarget` و`redirectKind` القابلة للقيمة الفارغة.
وتحتفظ الصفوف القائمة بقيمة `NULL` لا بقيمة مُعاد تعبئتها. ويكتب iOS ملف JSON
واحدًا ذريًا ويطبّق قواعد الاحتفاظ والترتيب نفسها. ويستثني النسخ الاحتياطي
مخزني القياسات والإعدادات على المنصتين.

التصدير يبدأه المستخدم ويتم محليًا. ويكتب Android عبر Storage Access Framework،
ويستخدم iOS منتقي المستندات في النظام. يحمل JSONL المغلّف
`{"format":"resonance.measurements","version":2,...}` و`schema_version` على كل
سجل. ويحوي CSV عمود `schema_version`. والمخطط 2 إضافي محض عن المخطط 1: ثلاثة
حقول جديدة، دون إعادة تسمية حقل أو تغيير نوعه.

## القياسات

لا توجد قياسات أداء منشورة. يعرض Resonance أزمنة طلب واحد يبدأه المستخدم. وهو
ليس اختبار إنتاجية ولا تأهيل شبكة ولا مقارنة بين أجهزة.

## الحدود

- يُجرَّب عنوان واحد محلول. لا Happy Eyeballs ولا تراجع بين العناوين.
- HTTP/1.0 وHTTP/1.1 فقط. لا ALPN ولا HTTP/2.
- تُصنَّف إعادة التوجيه ولا تُتبع.
- يُهمَل جسم الاستجابة بعد 64 KiB ولا يُحفظ أبدًا.
- يحتفظ Room وسجل iOS بـ 2,000 صف كحد أقصى، وتُقلَّم الصفوف الأقدم.
- التطبيق ليس اختبار وصول متصفح ولا ping ICMP ولا قياسًا لجودة Wi-Fi أو
  الشبكة الخلوية أو VPN الفيزيائية.
- الاختبارات الآلية تحتاج محاكيًا أو جهازًا. يشغّلها CI على محاكي API 36،
  ويحتاج تشغيلها محليًا جهازًا مُقلعًا.
- الإصدار الموقّع يحتاج مخزن مفاتيح المالك. ولا يحوي المستودع سر توقيع.

<p align="center"><picture><source media="(prefers-color-scheme: light)" srcset="assets/brand/lockup-horizontal-light.svg"><img src="assets/brand/lockup-horizontal-dark.svg" alt="Sifr" width="240"></picture><br><sub><a href="https://sifr.is-a.dev/p/resonance/">Resonance</a> · part of <a href="https://sifr.is-a.dev">Sifr</a> · <a href="assets/brand/README.md">Brand assets</a></sub></p>

## الترخيص

MIT؛ راجع [LICENSE](LICENSE).

---

[English README](README.md)

</div>
