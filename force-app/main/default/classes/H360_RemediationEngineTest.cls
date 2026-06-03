@IsTest
private class H360_RemediationEngineTest {

    // ─────────────────────────────────────────────────────────────────────────
    // Helper: create a minimal Scan_Result__c record to use as parent
    // ─────────────────────────────────────────────────────────────────────────
    private static Id createScanResult() {
        Scan_Result__c sr = new Scan_Result__c();
        insert sr;
        return sr.Id;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Helper builders for scanner result objects
    // ─────────────────────────────────────────────────────────────────────────

    /** Returns an ApexScanResult with a single FindingDetail configured via flags. */
    private static H360_ApexClassScanner.ApexScanResult buildApexResult(
        Boolean hasInvocable,
        Boolean hasAuraEnabled,
        Boolean hasRestResource,
        Boolean hasSoqlInLoop,
        Boolean hasDescription,
        Boolean hasHardcodedUrl,
        Boolean hasGoodCoverage,
        Integer coveragePct
    ) {
        H360_ApexClassScanner.FindingDetail fd = new H360_ApexClassScanner.FindingDetail();
        fd.className        = 'TestApexClass';
        fd.hasInvocable     = hasInvocable;
        fd.hasAuraEnabled   = hasAuraEnabled;
        fd.hasRestResource  = hasRestResource;
        fd.hasSoqlInLoop    = hasSoqlInLoop;
        fd.hasDescription   = hasDescription;
        fd.hasHardcodedUrl  = hasHardcodedUrl;
        fd.hasGoodCoverage  = hasGoodCoverage;
        fd.coveragePct      = coveragePct;

        H360_ApexClassScanner.ApexScanResult result = new H360_ApexClassScanner.ApexScanResult();
        result.findings = new List<H360_ApexClassScanner.FindingDetail>{ fd };
        return result;
    }

    /** Returns a FlowScanResult with one FlowDetail. */
    private static H360_FlowScanner.FlowScanResult buildFlowResult(
        Integer score,
        Boolean hasDescription,
        Boolean isHeadlessReady,
        Boolean isActive,
        Boolean isScreenFlow
    ) {
        H360_FlowScanner.FlowDetail fd = new H360_FlowScanner.FlowDetail();
        fd.hasDescription   = hasDescription;
        fd.isHeadlessReady  = isHeadlessReady;
        fd.isActive         = isActive;
        fd.isScreenFlow     = isScreenFlow;

        H360_FlowScanner.FlowScanResult result = new H360_FlowScanner.FlowScanResult();
        result.score    = score;
        result.findings = new List<H360_FlowScanner.FlowDetail>{ fd };
        return result;
    }

    /** Returns a MetadataScanResult with one ObjectDetail. */
    private static H360_MetadataScanner.MetadataScanResult buildMetaResult(
        Integer totalFields,
        Integer fieldsWithDesc
    ) {
        H360_MetadataScanner.ObjectDetail od = new H360_MetadataScanner.ObjectDetail();
        od.objectName   = 'Account';
        od.objectLabel  = 'Account';
        od.totalFields  = totalFields;
        od.fieldsWithDesc = fieldsWithDesc;
        od.descCoverage = totalFields > 0
            ? (Integer)Math.floor((fieldsWithDesc * 100.0) / totalFields)
            : 100;

        H360_MetadataScanner.MetadataScanResult result = new H360_MetadataScanner.MetadataScanResult();
        result.objectDetails = new List<H360_MetadataScanner.ObjectDetail>{ od };
        return result;
    }

    /** Returns an IntegrationScanResult. */
    private static H360_IntegrationScanner.IntegrationScanResult buildIntegResult(
        Integer score,
        Integer apexWithHardcoded,
        Integer totalConnectedApps,
        Integer totalExternalClientApps,
        Integer apexWithNamedCred
    ) {
        H360_IntegrationScanner.IntegrationScanResult result =
            new H360_IntegrationScanner.IntegrationScanResult();
        result.score                  = score;
        result.apexWithHardcoded      = apexWithHardcoded;
        result.totalConnectedApps     = totalConnectedApps;
        result.totalExternalClientApps = totalExternalClientApps;
        result.apexWithNamedCred      = apexWithNamedCred;
        return result;
    }

    /** Returns empty/perfect versions of all scanner results (score = 100, no issues). */
    private static H360_ApexClassScanner.ApexScanResult emptyApexResult() {
        H360_ApexClassScanner.ApexScanResult r = new H360_ApexClassScanner.ApexScanResult();
        r.findings = new List<H360_ApexClassScanner.FindingDetail>();
        return r;
    }

    private static H360_FlowScanner.FlowScanResult perfectFlowResult() {
        H360_FlowScanner.FlowScanResult r = new H360_FlowScanner.FlowScanResult();
        r.score    = 100;
        r.findings = new List<H360_FlowScanner.FlowDetail>();
        return r;
    }

    private static H360_MetadataScanner.MetadataScanResult emptyMetaResult() {
        H360_MetadataScanner.MetadataScanResult r = new H360_MetadataScanner.MetadataScanResult();
        r.objectDetails = new List<H360_MetadataScanner.ObjectDetail>();
        return r;
    }

    private static H360_IntegrationScanner.IntegrationScanResult perfectIntegResult() {
        return buildIntegResult(100, 0, 0, 0, 0);
    }

    // =========================================================================
    // TEST: No findings when everything is perfect
    // =========================================================================
    @IsTest
    static void testNoFindings_WhenEverythingPerfect() {
        Id srId = createScanResult();

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId,
            emptyApexResult(),
            perfectFlowResult(),
            emptyMetaResult(),
            perfectIntegResult()
        );
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Id FROM Scan_Finding__c WHERE Scan_Result__c = :srId];
        System.assertEquals(0, findings.size(),
            'Expected zero findings when all scans are perfect.');
    }

    // =========================================================================
    // TEST: Apex — No Agent Entry Point finding
    // =========================================================================
    @IsTest
    static void testApex_NoAgentEntryPoint() {
        Id srId = createScanResult();

        // No invocable, no aura, no rest → triggers "No Agent Entry Point"
        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(false, false, false, false, true, false, true, 80);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c, Phase__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('No Agent Entry Point', findings[0].Finding_Type__c);
        System.assertEquals('Medium', findings[0].Priority__c);
        System.assertEquals('Quick Win', findings[0].Phase__c);
    }

    // =========================================================================
    // TEST: Apex — SOQL Inside Loop finding
    // =========================================================================
    @IsTest
    static void testApex_SoqlInLoop() {
        Id srId = createScanResult();

        // hasInvocable=true so no entry-point finding; hasSoqlInLoop=true
        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(true, false, false, true, true, false, true, 80);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('SOQL Inside Loop', findings[0].Finding_Type__c);
        System.assertEquals('High', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Apex — Missing Documentation finding
    // =========================================================================
    @IsTest
    static void testApex_MissingDocumentation() {
        Id srId = createScanResult();

        // hasDescription = false
        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(true, false, false, false, false, false, true, 80);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c, Phase__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Missing Documentation', findings[0].Finding_Type__c);
        System.assertEquals('Low', findings[0].Priority__c);
        System.assertEquals('Quick Win', findings[0].Phase__c);
    }

    // =========================================================================
    // TEST: Apex — Hardcoded Endpoint URL finding
    // =========================================================================
    @IsTest
    static void testApex_HardcodedUrl() {
        Id srId = createScanResult();

        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(true, false, false, false, true, true, true, 80);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Hardcoded Endpoint URL', findings[0].Finding_Type__c);
        System.assertEquals('High', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Apex — Insufficient Test Coverage finding
    // =========================================================================
    @IsTest
    static void testApex_InsufficientTestCoverage() {
        Id srId = createScanResult();

        // hasGoodCoverage = false, coveragePct = 50
        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(true, false, false, false, true, false, false, 50);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c, Phase__c, Current_State__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Insufficient Test Coverage', findings[0].Finding_Type__c);
        System.assertEquals('High', findings[0].Priority__c);
        System.assertEquals('Refactor', findings[0].Phase__c);
        System.assert(findings[0].Current_State__c.contains('50%'),
            'Current state should mention the coverage percentage.');
    }

    // =========================================================================
    // TEST: Apex — All five findings on one class
    // =========================================================================
    @IsTest
    static void testApex_AllFindingsOnOneClass() {
        Id srId = createScanResult();

        // Worst-case: triggers all 5 apex findings
        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(false, false, false, true, false, true, false, 40);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(5, findings.size(), 'Expected 5 Apex findings.');
    }

    // =========================================================================
    // TEST: Apex — AuraEnabled suppresses "No Agent Entry Point"
    // =========================================================================
    @IsTest
    static void testApex_AuraEnabledSuppressesEntryPointFinding() {
        Id srId = createScanResult();

        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(false, true, false, false, true, false, true, 80);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        for (Scan_Finding__c f : findings) {
            System.assertNotEquals('No Agent Entry Point', f.Finding_Type__c,
                'AuraEnabled should suppress the No Agent Entry Point finding.');
        }
    }

    // =========================================================================
    // TEST: Flow — Score < 50 → High priority
    // =========================================================================
    @IsTest
    static void testFlow_LowScore_HighPriority() {
        Id srId = createScanResult();

        H360_FlowScanner.FlowScanResult flowResult =
            buildFlowResult(30, false, false, false, true);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), flowResult, emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c, Phase__c, Current_State__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Flow Readiness Below 100%', findings[0].Finding_Type__c);
        System.assertEquals('High', findings[0].Priority__c);
        System.assertEquals('Quick Win', findings[0].Phase__c);
        System.assert(findings[0].Current_State__c.contains('30%'));
    }

    // =========================================================================
    // TEST: Flow — Score 50–79 → Medium priority
    // =========================================================================
    @IsTest
    static void testFlow_MediumScore_MediumPriority() {
        Id srId = createScanResult();

        H360_FlowScanner.FlowScanResult flowResult =
            buildFlowResult(65, false, true, true, false);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), flowResult, emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Priority__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Medium', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Flow — Score 80–99 → Low priority
    // =========================================================================
    @IsTest
    static void testFlow_HighScore_LowPriority() {
        Id srId = createScanResult();

        H360_FlowScanner.FlowScanResult flowResult =
            buildFlowResult(90, false, true, true, false);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), flowResult, emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Priority__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Low', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Flow — Score = 100 → No finding
    // =========================================================================
    @IsTest
    static void testFlow_PerfectScore_NoFinding() {
        Id srId = createScanResult();

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Id FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(0, findings.size(),
            'Score of 100 should produce no Flow finding.');
    }

    // =========================================================================
    // TEST: Metadata — Missing field descriptions finding
    // =========================================================================
    @IsTest
    static void testMetadata_MissingFieldDescriptions() {
        Id srId = createScanResult();

        // 10 fields, only 2 described → descCoverage = 20%
        H360_MetadataScanner.MetadataScanResult metaResult = buildMetaResult(10, 2);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), metaResult, perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c, Current_State__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Poor Field Description Coverage', findings[0].Finding_Type__c);
        System.assert(findings[0].Current_State__c.contains('2/10'));
    }

    // =========================================================================
    // TEST: Metadata — descCoverage < 20 → High priority
    // =========================================================================
    @IsTest
    static void testMetadata_VeryLowCoverage_HighPriority() {
        Id srId = createScanResult();

        // 10 fields, 1 described → 10% coverage → High
        H360_MetadataScanner.MetadataScanResult metaResult = buildMetaResult(10, 1);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), metaResult, perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Priority__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals('High', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Metadata — All fields described → No finding
    // =========================================================================
    @IsTest
    static void testMetadata_AllFieldsDescribed_NoFinding() {
        Id srId = createScanResult();

        H360_MetadataScanner.MetadataScanResult metaResult = buildMetaResult(5, 5);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), metaResult, perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Id FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(0, findings.size(),
            'Full field description coverage should produce no Metadata finding.');
    }

    // =========================================================================
    // TEST: Metadata — Zero fields → No finding
    // =========================================================================
    @IsTest
    static void testMetadata_ZeroFields_NoFinding() {
        Id srId = createScanResult();

        H360_MetadataScanner.MetadataScanResult metaResult = buildMetaResult(0, 0);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), metaResult, perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Id FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(0, findings.size(),
            'Object with 0 fields should not produce a Metadata finding.');
    }

    // =========================================================================
    // TEST: Integration — Score < 100 → Finding created
    // =========================================================================
    @IsTest
    static void testIntegration_LowScore_FindingCreated() {
        Id srId = createScanResult();

        H360_IntegrationScanner.IntegrationScanResult integResult =
            buildIntegResult(40, 3, 2, 0, 1);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), emptyMetaResult(), integResult);
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Type__c, Priority__c, Phase__c, Current_State__c
             FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(1, findings.size());
        System.assertEquals('Integration Readiness Below 100%', findings[0].Finding_Type__c);
        System.assertEquals('High', findings[0].Priority__c);
        System.assertEquals('Architecture', findings[0].Phase__c);
        System.assert(findings[0].Current_State__c.contains('40%'));
    }

    // =========================================================================
    // TEST: Integration — Score 50–79 → Medium priority
    // =========================================================================
    @IsTest
    static void testIntegration_MediumScore_MediumPriority() {
        Id srId = createScanResult();

        H360_IntegrationScanner.IntegrationScanResult integResult =
            buildIntegResult(70, 1, 1, 0, 2);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), emptyMetaResult(), integResult);
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Priority__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals('Medium', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Integration — Score 80–99 → Low priority
    // =========================================================================
    @IsTest
    static void testIntegration_HighScore_LowPriority() {
        Id srId = createScanResult();

        H360_IntegrationScanner.IntegrationScanResult integResult =
            buildIntegResult(85, 0, 1, 1, 3);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), emptyMetaResult(), integResult);
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Priority__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals('Low', findings[0].Priority__c);
    }

    // =========================================================================
    // TEST: Integration — Score = 100 → No finding
    // =========================================================================
    @IsTest
    static void testIntegration_PerfectScore_NoFinding() {
        Id srId = createScanResult();

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, emptyApexResult(), perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Id FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assertEquals(0, findings.size(),
            'Integration score of 100 should produce no finding.');
    }

    // =========================================================================
    // TEST: Finding naming — F-0001 format
    // =========================================================================
    @IsTest
    static void testFindingNaming_SequentialFormat() {
        Id srId = createScanResult();

        // Trigger 2 apex findings: no entry point + soql in loop
        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(false, false, false, true, true, false, true, 80);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Name FROM Scan_Finding__c WHERE Scan_Result__c = :srId ORDER BY Name];

        System.assertEquals('F-0001', findings[0].Name);
        System.assertEquals('F-0002', findings[1].Name);
    }

    // =========================================================================
    // TEST: Finding_Status__c defaults to 'Open'
    // =========================================================================
    @IsTest
    static void testFindingStatus_DefaultsToOpen() {
        Id srId = createScanResult();

        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(false, false, false, false, false, false, false, 50);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Finding_Status__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        for (Scan_Finding__c f : findings) {
            System.assertEquals('Open', f.Finding_Status__c,
                'All new findings should default to Open status.');
        }
    }

    // =========================================================================
    // TEST: 200-finding cap — over limit is trimmed
    // =========================================================================
    @IsTest
    static void testFindingCap_Max200() {
        Id srId = createScanResult();

        // Create 201 Apex class findings (each with all 5 issues = 201 * 5 = 1005 potential)
        // Use 50 classes each triggering all 5 issues → 250 findings → capped at 200
        H360_ApexClassScanner.ApexScanResult apexResult = new H360_ApexClassScanner.ApexScanResult();
        apexResult.findings = new List<H360_ApexClassScanner.FindingDetail>();

        for (Integer i = 0; i < 50; i++) {
            H360_ApexClassScanner.FindingDetail fd = new H360_ApexClassScanner.FindingDetail();
            fd.className        = 'Class' + i;
            fd.hasInvocable     = false;
            fd.hasAuraEnabled   = false;
            fd.hasRestResource  = false;
            fd.hasSoqlInLoop    = true;
            fd.hasDescription   = false;
            fd.hasHardcodedUrl  = true;
            fd.hasGoodCoverage  = false;
            fd.coveragePct      = 40;
            apexResult.findings.add(fd);
        }

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, perfectFlowResult(), emptyMetaResult(), perfectIntegResult());
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Id FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        System.assert(findings.size() <= 200,
            'Findings should be capped at 200, got: ' + findings.size());
    }

    // =========================================================================
    // TEST: calcPhaseHours — correct bucketing and totals
    // =========================================================================
    @IsTest
    static void testCalcPhaseHours() {
        List<Scan_Finding__c> findings = new List<Scan_Finding__c>{
            makeFindingInMemory('Quick Win',    2.0),
            makeFindingInMemory('Quick Win',    1.5),
            makeFindingInMemory('Refactor',     4.0),
            makeFindingInMemory('Architecture', 8.0),
            makeFindingInMemory('Architecture', 3.0)
        };

        Test.startTest();
        Map<String, Decimal> hours = H360_RemediationEngine.calcPhaseHours(findings);
        Test.stopTest();

        System.assertEquals(3.5, hours.get('p1'), 'Quick Win hours should total 3.5');
        System.assertEquals(4.0, hours.get('p2'), 'Refactor hours should total 4.0');
        System.assertEquals(11.0, hours.get('p3'), 'Architecture hours should total 11.0');
    }

    // =========================================================================
    // TEST: calcPhaseHours — null Effort_Hours__c treated as 0
    // =========================================================================
    @IsTest
    static void testCalcPhaseHours_NullEffortTreatedAsZero() {
        Scan_Finding__c f = new Scan_Finding__c();
        f.Phase__c        = 'Quick Win';
        f.Effort_Hours__c = null;

        Test.startTest();
        Map<String, Decimal> hours =
            H360_RemediationEngine.calcPhaseHours(new List<Scan_Finding__c>{ f });
        Test.stopTest();

        System.assertEquals(0, hours.get('p1'),
            'Null effort hours should be treated as 0.');
    }

    // =========================================================================
    // TEST: calcPhaseHours — empty list returns zero totals
    // =========================================================================
    @IsTest
    static void testCalcPhaseHours_EmptyList() {
        Test.startTest();
        Map<String, Decimal> hours =
            H360_RemediationEngine.calcPhaseHours(new List<Scan_Finding__c>());
        Test.stopTest();

        System.assertEquals(0, hours.get('p1'));
        System.assertEquals(0, hours.get('p2'));
        System.assertEquals(0, hours.get('p3'));
    }

    // =========================================================================
    // TEST: All categories combined produce correct findings
    // =========================================================================
    @IsTest
    static void testAllCategories_Combined() {
        Id srId = createScanResult();

        H360_ApexClassScanner.ApexScanResult apexResult =
            buildApexResult(false, false, false, false, false, false, false, 50);
        H360_FlowScanner.FlowScanResult flowResult =
            buildFlowResult(60, false, false, true, true);
        H360_MetadataScanner.MetadataScanResult metaResult = buildMetaResult(10, 3);
        H360_IntegrationScanner.IntegrationScanResult integResult =
            buildIntegResult(75, 2, 1, 0, 1);

        Test.startTest();
        H360_RemediationEngine.generateFindings(
            srId, apexResult, flowResult, metaResult, integResult);
        Test.stopTest();

        List<Scan_Finding__c> findings =
            [SELECT Category__c FROM Scan_Finding__c WHERE Scan_Result__c = :srId];

        Set<String> categories = new Set<String>();
        for (Scan_Finding__c f : findings) {
            categories.add(f.Category__c);
        }

        System.assert(categories.contains('Apex'),        'Expected Apex category.');
        System.assert(categories.contains('Flow'),        'Expected Flow category.');
        System.assert(categories.contains('Metadata'),    'Expected Metadata category.');
        System.assert(categories.contains('Integration'), 'Expected Integration category.');
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Private helper: creates an in-memory (not inserted) Scan_Finding__c
    // ─────────────────────────────────────────────────────────────────────────
    private static Scan_Finding__c makeFindingInMemory(String phase, Decimal effortHours) {
        Scan_Finding__c f = new Scan_Finding__c();
        f.Phase__c        = phase;
        f.Effort_Hours__c = effortHours;
        return f;
    }
}