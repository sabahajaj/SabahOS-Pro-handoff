# مصادر بناء SabahOS (محدّثة 2026-12-04)

- قاعدة النظام: Ubuntu Base 24.04.5 LTS Noble amd64، من `https://cdimage.ubuntu.com/ubuntu-base/releases/noble/release/ubuntu-base-24.04.5-base-amd64.tar.gz`. بصمة SHA-256 المتحقق منها: `e77b6f10c2590cef872b33ee9f635a0e3fd1f57fb074c0e52b5c7f56147a0c86`.
- مستودعات الحزم: `http://archive.ubuntu.com/ubuntu` و`http://security.ubuntu.com/ubuntu`، مع مفاتيح Ubuntu الرسمية. لا يتم تعطيل APT signature checking.
- Firefox ESR: مستودع Mozilla الرسمي `https://packages.mozilla.org/apt`، مفتاحه محفوظ داخل rootfs ويُتحقق من بصمته `35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3`.
- VSCodium: تعليمات المشروع الرسمية `https://vscodium.com/install`. صفحة التثبيت توصي بمستودع `https://download.vscodium.com/debs` لتوزيعات Ubuntu 24.04 أو أحدث وبمفتاح `https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/-/raw/master/pub.gpg`. بصمة المفتاح الذي نُزّل من ذلك الرابط: `1302DE60231889FE1EBACADC54678CF75A278D9C`; SHA-256 للملف الخام المحفوظ: `dbdfd9af3b83b72a24c89160ce7638418142e2cf4736ab53e5061e10070f13c1`.
- صورة شاشة الإقلاع وصورة واجهة سطح المكتب المرفقتان من المستخدم محفوظتان محليًا في `assets/boot-logo-reference.jpg` و`assets/desktop-reference.jpg`. صورة شاشة الإقلاع المصغرة: `assets/boot-splash.jpg`.

لا يثبت تسجيل المصدر أو تنزيل المفتاح وحده نجاح تثبيت الحزمة؛ نجاح VSCodium وFirefox يُسجَّل فقط بعد تثبيتهما والتحقق من الحزم في rootfs.

- ملف مفتاح Mozilla المحفوظ محليًا في `assets/mozilla-archive-keyring.gpg` بصمة SHA-256: `a22e1a7885381e4005b61884a5205892c39d15f5c262555e38b4fe5402ca8895`. بصمة المفتاح OpenPGP مطابقة لـ`35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3`، والمستودع الرسمي هو `https://packages.mozilla.org/apt`.
- سكربت `prepare-rootfs.sh` يعيد استخراج الأرشيف بعد فحص البصمة، يثبت مفتاح Mozilla المحلي، يضبط مصادر Noble وMozilla، ثم يجري `apt-get update` دون تعطيل التحقق من التوقيعات.
