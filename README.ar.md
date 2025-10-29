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