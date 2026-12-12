<div dir="rtl">

# CloudPulse — معمارية تطبيق ويب قابل للتوسّع وعالي التوافر على AWS

**مشروع تخرج شهادة `AWS Solutions Architect - Associate (SAA-C03)` · المشروع الأول**

**CloudPulse** هو تصميم مرجعي بمستوى الإنتاج (Production-Grade) لتطبيق ويب عديم الحالة (`Stateless`) لإدارة ومتابعة حالة الخدمات والحوادث التشغيلية، مبني بالكامل كـ **Infrastructure as Code (`Dual-IaC`)** بتطابق كامل عبر **5 قوالب `AWS CloudFormation` مقسّمة إلى طبقات** و**5 Modules باستخدام `Terraform`** مع فحص آلي عبر `GitHub Actions`.

---

## الرسم المعماري للنظام

![CloudPulse Multi-AZ AWS Architecture](docs/diagrams/architecture.png)

- النسخة التفاعلية (HTML): [docs/diagrams/architecture.html](docs/diagrams/architecture.html)
- مخطط الشبكات والأمان (Defense-in-Depth): [docs/diagrams/network-and-security.png](docs/diagrams/network-and-security.png)

---

## ملخص التصميم المعماري

- **الشبكة (`VPC 10.10.0.0/16`)**: مقسَّمة إلى 3 طبقات عبر منطقتي توافر (`2 AZs`):
  - **Public Subnets** (`10.10.1.0/24` و`10.10.2.0/24`): تستضيف الـ `ALB` وبوابتي `NAT Gateway` (بوابة مستقلة لكل AZ لضمان عدم وجود نقطة فشل واحدة).
  - **Private App Subnets** (`10.10.11.0/24` و`10.10.12.0/24`): تستضيف خوادم `EC2` بدون عناوين IP عامة، وتتصل بـ `S3` مجاناً عبر `S3 Gateway VPC Endpoint`.
  - **Isolated Data Subnets** (`10.10.21.0/24` و`10.10.22.0/24`): معزولة تماماً (جدول توجيه `local` فقط بدون إنترنت أو `NAT`) وتستضيف قاعدة بيانات `RDS PostgreSQL 16 Multi-AZ`.
- **الحماية الطرفية وتوزيع الحمل (`Route 53 + AWS WAFv2 + ALB`)**:
  - حماية `AWS WAFv2` تشمل 4 مجموعات قواعد مُدارة لثغرات `OWASP Top 10` + قاعدة `Rate Limiting` لكل IP (`1500 طلب / 5 دقائق`).
  - قواعد توجيه Layer 7 على الـ `ALB`: حظر مسارات `/admin*` مباشرةً برد `403`، وتوجيه `/api/*` و`/` للـ Target Group مع فحص صحة دوري على `/health`.
- **الحوسبة والتوسّع التلقائي (`EC2 Auto Scaling`)**:
  - قوالب `Amazon Linux 2023` مع فرض `IMDSv2` وتشفير أقراص `gp3`.
  - دمج سياستي توسّع: **`Target Tracking`** (متوسط CPU بنسبة 50%) + **`Step Scaling`** للاستجابة الفورية لارتفاع الطلبات المفاجئ (`RequestCountPerTarget`).
- **قاعدة البيانات والأسرار (`RDS Multi-AZ + Secrets Manager`)**:
  - نسخ متزامن عبر منطقتي توافر مع التحويل التلقائي عند الأعطال (`Automated Failover`)، تشفير البيانات أثناء التخزين والنقل (`rds.force_ssl = 1`)، وإدارة كلمة المرور تلقائياً داخل `AWS Secrets Manager` دون كتابة أي أسرار في الكود.
- **توصيل الملفات الثابتة (`CloudFront + Private S3 via OAC`)**:
  - توزيع عالمي عبر `CloudFront` باستخدام `Origin Access Control (SigV4)` مع حظر كامل للوصول العام إلى `S3` وفرض رؤوس الأمان (`HSTS`, `X-Frame-Options`).
- **إدارة آمنة بدون Bastion أو SSH**:
  - الوصول التشغيلي يتم حصرياً عبر `AWS Systems Manager Session Manager` بصلاحيات `IAM` دون فتح المنفذ `22` نهائياً.
- **المراقبة والتنبيهات (`CloudWatch + SNS + VPC Flow Logs`)**:
  - لوحة تحكم تشغيلية (`Dashboard`) بـ 6 مؤشرات، و7 تنبيهات `CloudWatch Alarms` مربوطة بـ `SNS Topic` مشفّر، مع تفعيل `VPC Flow Logs`.

---

## التقرير والعرض التقديمي (Deliverables)

- **التقرير الهندسي التنفيذي (7 صفحات — يتضمن المخططين الرسميين + مخطط التكلفة)**: [CloudPulse-Architecture-Report.pdf](docs/deliverables/CloudPulse-Architecture-Report.pdf)
- **العرض التقديمي التنفيذي (12 شريحة — يتضمن المخططين الرسميين + مخطط التكلفة + Speaker Notes)**: [PDF](docs/deliverables/CloudPulse-Architecture-Presentation.pdf) · [PowerPoint القابل للتعديل (.pptx)](docs/deliverables/CloudPulse-Architecture-Presentation.pptx)

---

## هيكل المشروع وروابط التوثيق

- [README.md](README.md): التوثيق الإنجليزي الكامل للمشروع ومطابقته لمحاور `AWS Well-Architected Framework`.
- [docs/network-design.md](docs/network-design.md): تفاصيل الـ CIDRs وجداول التوجيه وربط الـ Security Groups وقواعد الـ NACLs.
- [docs/security-and-waf.md](docs/security-and-waf.md): تفاصيل الأمان المتعدد الطبقات ومطابقة قواعد `WAF` مع `OWASP Top 10`.
- [docs/architecture-decisions.md](docs/architecture-decisions.md): سجل القرارات المعمارية (`ADRs`) والمفاضلات الهندسية.
- [docs/cost-estimation.md](docs/cost-estimation.md): التقدير الشهري للتكلفة (بيئة الإنتاج مقابل بيئة التطوير) وطرق ترشيد النفقات.
- [docs/deployment-and-validation.md](docs/deployment-and-validation.md): دليل التحقق المحلي، النشر على `AWS`، اختبارات الـ Failover، وحذف الموارد.
- `infra/stacks/`: قوالب `AWS CloudFormation` الخمسة (`01-network.yaml` حتى `05-observability.yaml`).
- `infra/terraform/`: البنية التحتية الكاملة بـ `Terraform` (5 Modules مطابقة 1:1 مع ملفات `prod.tfvars` و`dev.tfvars`).
- `app/`: كود تطبيق `Flask` والملفات الثابتة والاختبارات الآلية (`app/tests/test_app.py`).
- `scripts/`: سكربتات التحقق والنشر والحذف لكل من `CloudFormation` و`Terraform` (`validate.sh`, `deploy.sh`, `deploy-tf.sh`, `verify.sh`, `destroy.sh`, `destroy-tf.sh`).
- `.github/workflows/validate.yml`: فحص CI تلقائي لقوالب `CloudFormation` وأكواد `Terraform` واختبارات التطبيق.

---

## التحقق المحلي (بدون حساب AWS)

```bash
./scripts/validate.sh
```

> تم التحقق من جميع القوالب الخمسة باستخدام `cfn-lint` بدون أي أخطاء أو تحذيرات، كما تم التحقق من تطابق كافة الـ `Exports` و`Fn::ImportValue` وتشغيل جميع اختبارات التطبيق بنجاح محلياً. لم يتم نشر القوالب على حساب `AWS` حي ضمن هذا التسليم لتجنّب الفوترة، وهي جاهزة للنشر الفوري عبر `./scripts/deploy.sh`.

</div>
