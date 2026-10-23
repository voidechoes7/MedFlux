// Reference intervals verified against NBME Laboratory Values on 2026-10-23.
// https://www.nbme.org/laboratory-values/
class LabReferenceValue {
  const LabReferenceValue({
    required this.category,
    required this.section,
    required this.test,
    required this.conventional,
    required this.si,
  });

  final String category;
  final String section;
  final String test;
  final String conventional;
  final String si;

  bool matches(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return true;
    return '$category $section $test $conventional $si'
        .toLowerCase()
        .contains(normalized);
  }
}

const labReferenceCategories = <String>[
  'Chemistry',
  'Lipids & iron',
  'Endocrine',
  'Hematology',
  'Fluids & urine',
];

List<LabReferenceValue> searchLabReferenceValues({
  String query = '',
  String? category,
}) =>
    labReferenceValues
        .where((value) =>
            (category == null || value.category == category) &&
            value.matches(query))
        .toList(growable: false);

const labReferenceValues = <LabReferenceValue>[
  LabReferenceValue(category: 'Chemistry', section: 'Electrolytes', test: 'Sodium (Na+)', conventional: '136–146 mEq/L', si: '136–146 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Electrolytes', test: 'Potassium (K+)', conventional: '3.5–5.0 mEq/L', si: '3.5–5.0 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Electrolytes', test: 'Chloride (Cl−)', conventional: '95–105 mEq/L', si: '95–105 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Electrolytes', test: 'Bicarbonate (HCO3−)', conventional: '22–28 mEq/L', si: '22–28 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Urea nitrogen', conventional: '7–18 mg/dL', si: '2.5–6.4 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Creatinine', conventional: '0.6–1.2 mg/dL', si: '53–106 μmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Glucose, fasting', conventional: '70–100 mg/dL', si: '3.8–5.6 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Glucose, random/nonfasting', conventional: '<140 mg/dL', si: '<7.77 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Calcium', conventional: '8.4–10.2 mg/dL', si: '2.1–2.6 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Magnesium (Mg2+)', conventional: '1.5–2.0 mg/dL', si: '0.75–1.0 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'General chemistry', test: 'Phosphorus, inorganic', conventional: '3.0–4.5 mg/dL', si: '1.0–1.5 mmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Alanine aminotransferase (ALT)', conventional: '10–40 U/L', si: '10–40 U/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Aspartate aminotransferase (AST)', conventional: '12–38 U/L', si: '12–38 U/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Alkaline phosphatase', conventional: '25–100 U/L', si: '25–100 U/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Bilirubin, total', conventional: '0.1–1.0 mg/dL', si: '2–17 μmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Bilirubin, direct', conventional: '0.0–0.3 mg/dL', si: '0–5 μmol/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Protein, total', conventional: '6.0–7.8 g/dL', si: '60–78 g/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Albumin', conventional: '3.5–5.5 g/dL', si: '35–55 g/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Hepatic', test: 'Globulin', conventional: '2.3–3.5 g/dL', si: '23–35 g/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Amylase', conventional: '25–125 U/L', si: '25–125 U/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Lipase', conventional: '13–60 U/L', si: '13–60 U/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Creatinine clearance', conventional: 'Male 97–137; Female 88–128 mL/min', si: 'Same'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Creatine kinase', conventional: 'Male 25–90; Female 10–70 U/L', si: 'Same'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Lactate dehydrogenase', conventional: '45–200 U/L', si: '45–200 U/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Osmolality', conventional: '275–295 mOsmol/kg H2O', si: 'Same'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Troponin I', conventional: '≤0.04 ng/mL', si: '≤0.04 μg/L'),
  LabReferenceValue(category: 'Chemistry', section: 'Other serum', test: 'Uric acid', conventional: '3.0–8.2 mg/dL', si: '0.18–0.48 mmol/L'),

  LabReferenceValue(category: 'Lipids & iron', section: 'Lipids', test: 'Cholesterol, total', conventional: 'Normal <200; High >240 mg/dL', si: '<5.2; >6.2 mmol/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Lipids', test: 'HDL cholesterol', conventional: '40–60 mg/dL', si: '1.0–1.6 mmol/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Lipids', test: 'LDL cholesterol', conventional: '<160 mg/dL', si: '<4.2 mmol/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Lipids', test: 'Triglycerides', conventional: 'Normal <150; Borderline 151–199 mg/dL', si: '<1.70; 1.71–2.25 mmol/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Iron studies', test: 'Ferritin', conventional: 'Male 20–250; Female 10–120 ng/mL', si: 'Male 20–250; Female 10–120 μg/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Iron studies', test: 'Iron', conventional: 'Male 65–175; Female 50–170 μg/dL', si: 'Male 11.6–31.3; Female 9.0–30.4 μmol/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Iron studies', test: 'Total iron-binding capacity', conventional: '250–400 μg/dL', si: '44.8–71.6 μmol/L'),
  LabReferenceValue(category: 'Lipids & iron', section: 'Iron studies', test: 'Transferrin', conventional: '200–360 mg/dL', si: '2.0–3.6 g/L'),

  LabReferenceValue(category: 'Endocrine', section: 'Pituitary/gonadal', test: 'Follicle-stimulating hormone', conventional: 'Male 4–25; Premenopause 4–30; Midcycle 10–90; Postmenopause 40–250 mIU/mL', si: 'Same IU/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Pituitary/gonadal', test: 'Luteinizing hormone', conventional: 'Male 6–23; Follicular 5–30; Midcycle 75–150; Postmenopause 30–200 mIU/mL', si: 'Same IU/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Pituitary/gonadal', test: 'Growth hormone, arginine stimulation', conventional: 'Fasting <5; stimulated >7 ng/mL', si: '<5; >7 μg/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Pituitary/gonadal', test: 'Prolactin', conventional: 'Male <17; Female <25 ng/mL', si: 'Male <17; Female <25 μg/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Adrenal', test: 'Cortisol', conventional: '0800 h 5–23; 1600 h 3–15 μg/dL; 2000 h <50% of 0800 h', si: '138–635; 82–413 nmol/L; fraction <0.50'),
  LabReferenceValue(category: 'Endocrine', section: 'Thyroid', test: 'TSH', conventional: '0.4–4.0 μU/mL', si: '0.4–4.0 mIU/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Thyroid', test: 'Triiodothyronine (T3)', conventional: '100–200 ng/dL', si: '1.5–3.1 nmol/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Thyroid', test: 'T3 resin uptake', conventional: '25%–35%', si: '0.25–0.35'),
  LabReferenceValue(category: 'Endocrine', section: 'Thyroid', test: 'Thyroxine (T4)', conventional: '5–12 μg/dL', si: '64–155 nmol/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Thyroid', test: 'Free T4', conventional: '0.9–1.7 ng/dL', si: '12.0–21.9 pmol/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Thyroid', test: 'Thyroidal iodine (123I) uptake', conventional: '8%–30% of dose/24 h', si: '0.08–0.30/24 h'),
  LabReferenceValue(category: 'Endocrine', section: 'Parathyroid', test: 'Intact PTH', conventional: '10–60 pg/mL', si: '10–60 ng/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Immunoglobulins', test: 'IgA', conventional: '76–390 mg/dL', si: '0.76–3.90 g/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Immunoglobulins', test: 'IgE', conventional: '0–380 IU/mL', si: '0–380 kIU/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Immunoglobulins', test: 'IgG', conventional: '650–1500 mg/dL', si: '6.5–15.0 g/L'),
  LabReferenceValue(category: 'Endocrine', section: 'Immunoglobulins', test: 'IgM', conventional: '50–300 mg/dL', si: '0.5–3.0 g/L'),

  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'Hematocrit', conventional: 'Male 41%–53%; Female 36%–46%', si: 'Male 0.41–0.53; Female 0.36–0.46'),
  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'Hemoglobin', conventional: 'Male 13.5–17.5; Female 12.0–16.0 g/dL', si: 'Male 135–175; Female 120–160 g/L'),
  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'Mean corpuscular hemoglobin (MCH)', conventional: '25–35 pg/cell', si: '0.39–0.54 fmol/cell'),
  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'MCH concentration (MCHC)', conventional: '31%–36% Hb/cell', si: '4.8–5.6 mmol Hb/L'),
  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'Mean corpuscular volume (MCV)', conventional: '80–100 μm³', si: '80–100 fL'),
  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'Leukocyte count (WBC)', conventional: '4,500–11,000/mm³', si: '4.5–11.0 × 10⁹/L'),
  LabReferenceValue(category: 'Hematology', section: 'Differential', test: 'Neutrophils, segmented', conventional: '54%–62%', si: '0.54–0.62'),
  LabReferenceValue(category: 'Hematology', section: 'Differential', test: 'Neutrophils, bands', conventional: '3%–5%', si: '0.03–0.05'),
  LabReferenceValue(category: 'Hematology', section: 'Differential', test: 'Lymphocytes', conventional: '25%–33%', si: '0.25–0.33'),
  LabReferenceValue(category: 'Hematology', section: 'Differential', test: 'Monocytes', conventional: '3%–7%', si: '0.03–0.07'),
  LabReferenceValue(category: 'Hematology', section: 'Differential', test: 'Eosinophils', conventional: '1%–3%', si: '0.01–0.03'),
  LabReferenceValue(category: 'Hematology', section: 'Differential', test: 'Basophils', conventional: '0%–0.75%', si: '0.00–0.0075'),
  LabReferenceValue(category: 'Hematology', section: 'Complete blood count', test: 'Platelet count', conventional: '150,000–400,000/mm³', si: '150–400 × 10⁹/L'),
  LabReferenceValue(category: 'Hematology', section: 'Coagulation', test: 'PTT/aPTT', conventional: '25–40 seconds', si: '25–40 seconds'),
  LabReferenceValue(category: 'Hematology', section: 'Coagulation', test: 'Prothrombin time (PT)', conventional: '11–15 seconds', si: '11–15 seconds'),
  LabReferenceValue(category: 'Hematology', section: 'Coagulation', test: 'D-dimer', conventional: '≤250 ng/mL', si: '≤1.4 nmol/L'),
  LabReferenceValue(category: 'Hematology', section: 'Other hematologic', test: 'Reticulocyte count', conventional: '0.5%–1.5%', si: '0.005–0.015'),
  LabReferenceValue(category: 'Hematology', section: 'Other hematologic', test: 'Erythrocyte count (RBC)', conventional: 'Male 4.3–5.9; Female 3.5–5.5 million/mm³', si: 'Male 4.3–5.9; Female 3.5–5.5 × 10¹²/L'),
  LabReferenceValue(category: 'Hematology', section: 'Other hematologic', test: 'Erythrocyte sedimentation rate', conventional: 'Male 0–15; Female 0–20 mm/h', si: 'Same'),
  LabReferenceValue(category: 'Hematology', section: 'Other hematologic', test: 'CD4+ T-lymphocyte count', conventional: '≥500/mm³', si: '≥0.5 × 10⁹/L'),
  LabReferenceValue(category: 'Hematology', section: 'Endocrine', test: 'Hemoglobin A1c', conventional: '≤6%', si: '≤42 mmol/mol'),

  LabReferenceValue(category: 'Fluids & urine', section: 'Arterial blood gas, room air', test: 'PO2', conventional: '75–105 mm Hg', si: '10.0–14.0 kPa'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Arterial blood gas, room air', test: 'PCO2', conventional: '33–45 mm Hg', si: '4.4–5.9 kPa'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Arterial blood gas, room air', test: 'pH', conventional: '7.35–7.45', si: '[H+] 36–44 nmol/L'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Cerebrospinal fluid', test: 'Cell count', conventional: '0–5/mm³', si: '0–5 × 10⁶/L'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Cerebrospinal fluid', test: 'Chloride', conventional: '118–132 mEq/L', si: '118–132 mmol/L'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Cerebrospinal fluid', test: 'Gamma globulin', conventional: '3%–12% total proteins', si: '0.03–0.12'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Cerebrospinal fluid', test: 'Glucose', conventional: '40–70 mg/dL', si: '2.2–3.9 mmol/L'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Cerebrospinal fluid', test: 'Opening pressure', conventional: '70–180 mm H2O', si: 'Same'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Cerebrospinal fluid', test: 'Protein, total', conventional: '<40 mg/dL', si: '<0.40 g/L'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Urine', test: 'Calcium', conventional: '100–300 mg/24 h', si: '2.5–7.5 mmol/24 h'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Urine', test: 'Osmolality', conventional: '50–1200 mOsmol/kg H2O', si: 'Same'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Urine', test: 'Oxalate', conventional: '8–40 μg/mL', si: '90–445 μmol/L'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Urine', test: 'Protein, total', conventional: '<150 mg/24 h', si: '<0.15 g/24 h'),
  LabReferenceValue(category: 'Fluids & urine', section: 'Body mass index', test: 'BMI, adult', conventional: '19–25 kg/m²', si: 'Same'),
  LabReferenceValue(category: 'Endocrine', section: 'Urinary steroids', test: '17-Hydroxycorticosteroids', conventional: 'Male 3.0–10.0; Female 2.0–8.0 mg/24 h', si: 'Male 8.2–27.6; Female 5.5–22.0 μmol/24 h'),
  LabReferenceValue(category: 'Endocrine', section: 'Urinary steroids', test: '17-Ketosteroids, total', conventional: 'Male 8–20; Female 6–15 mg/24 h', si: 'Male 28–70; Female 21–52 μmol/24 h'),
  LabReferenceValue(category: 'Hematology', section: 'Blood volumes', test: 'Plasma volume', conventional: 'Male 25–43; Female 28–45 mL/kg', si: 'Male 0.025–0.043; Female 0.028–0.045 L/kg'),
  LabReferenceValue(category: 'Hematology', section: 'Blood volumes', test: 'Red cell volume', conventional: 'Male 20–36; Female 19–31 mL/kg', si: 'Male 0.020–0.036; Female 0.019–0.031 L/kg'),
];
