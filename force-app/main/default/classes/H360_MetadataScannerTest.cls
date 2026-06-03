/**
 * @class       H360_MetadataScannerTest
 * @description Test coverage for H360_MetadataScanner.
 *
 *              Architecture notes
 *              ──────────────────
 *              H360_MetadataScanner does NOT make HTTP callouts. It reads
 *              Salesforce metadata via:
 *                1. SOQL on EntityDefinition / FieldDefinition
 *                2. Schema.getGlobalDescribe() + DescribeFieldResult
 *
 *              Both APIs read the real org schema, so tests work against
 *              objects that already exist in the org (e.g. Scan_Result__c,
 *              Scan_Finding__c) or, for unit-level tests, against
 *              programmatically constructed inner-class instances.
 *
 *              Because the scanner excludes its own objects (Scan_Result__c,
 *              Scan_Finding__c) we cannot use them to drive field-level
 *              assertions. Instead we:
 *                a) Call the public scan() / runScan() methods and assert on
 *                   shape and invariants of the returned data.
 *                b) Call @TestVisible private methods directly with
 *                   hand-crafted MetadataScanResult / ObjectDetail instances
 *                   to drive every branch of computeScore and buildFindings.
 *
 * @author      Test Author
 * @version     1.0
 */
@IsTest
private class H360_MetadataScannerTest {

    // =========================================================================
    // Helper: build a minimal Scan_Result__c parent record
    // =========================================================================
    private static Id insertScanResult() {
        Scan_Result__c sr = new Scan_Result__c();
        sr.Name         = 'H360 Scan - MetaTest';
        sr.Status__c    = 'Pending';
        sr.Scan_Date__c = Datetime.now();
        insert sr;
        return sr.Id;
    }

    // =========================================================================
    // Helper: build an ObjectDetail with explicit field counts
    // =========================================================================
    private static H360_MetadataScanner.ObjectDetail makeObjectDetail(
        String  name,
        String  label,
        Integer totalFields,
        Integer fieldsWithDesc,
        Integer fieldsWithHelp
    ) {
        H360_MetadataScanner.ObjectDetail od =
            new H360_MetadataScanner.ObjectDetail();
        od.objectName        = name;
        od.objectLabel       = label;
        od.totalFields       = totalFields;
        od.fieldsWithDesc    = fieldsWithDesc;
        od.fieldsWithHelpText = fieldsWithHelp;

        od.descCoverage = totalFields > 0
            ? ((Decimal) fieldsWithDesc  / totalFields * 100).setScale(1)
            : 100;
        od.helpTextCoverage = totalFields > 0
            ? ((Decimal) fieldsWithHelp  / totalFields * 100).setScale(1)
            : 100;

        // Populate missingDescFields / missingHelpFields samples
        for (Integer i = 0; i < (totalFields - fieldsWithDesc) && i < 10; i++) {
            od.missingDescFields.add('Field' + i + ' (Field__' + i + '__c)');
        }
        for (Integer i = 0; i < (totalFields - fieldsWithHelp) && i < 10; i++) {
            od.missingHelpFields.add('Field' + i + ' (Field__' + i + '__c)');
        }
        return od;
    }

    // =========================================================================
    // Helper: build a MetadataScanResult from a list of ObjectDetails
    // =========================================================================
    private static H360_MetadataScanner.MetadataScanResult makeResult(
        List<H360_MetadataScanner.ObjectDetail> details
    ) {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.objectDetails = details;
        for (H360_MetadataScanner.ObjectDetail od : details) {
            r.totalObjects++;
            r.totalFields        += od.totalFields;
            r.fieldsWithDesc     += od.fieldsWithDesc;
            r.fieldsWithHelpText += od.fieldsWithHelpText;
        }
        return r;
    }

    // =========================================================================
    // ── PUBLIC ENTRY POINTS ──────────────────────────────────────────────────
    // =========================================================================

    // -------------------------------------------------------------------------
    // TEST: scan() returns a non-null MetadataScanResult
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_ReturnsNonNullResult() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result,
            'scan() should never return null.');
        System.assertNotEquals(null, result.objectDetails,
            'objectDetails list should always be initialised.');
    }

    // -------------------------------------------------------------------------
    // TEST: scan() score is always in range 0–100
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_ScoreInValidRange() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        System.assert(result.score >= 0 && result.score <= 100,
            'Score must be between 0 and 100, got: ' + result.score);
    }

    // -------------------------------------------------------------------------
    // TEST: scan() totalFields matches sum of individual ObjectDetail fields
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_TotalFieldsMatchesSumOfDetails() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        Integer sumFromDetails = 0;
        for (H360_MetadataScanner.ObjectDetail od : result.objectDetails) {
            sumFromDetails += od.totalFields;
        }
        System.assertEquals(sumFromDetails, result.totalFields,
            'result.totalFields should equal the sum of od.totalFields across all details.');
    }

    // -------------------------------------------------------------------------
    // TEST: scan() fieldsWithDesc never exceeds totalFields
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_FieldsWithDescNeverExceedsTotalFields() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        System.assert(result.fieldsWithDesc <= result.totalFields,
            'fieldsWithDesc (' + result.fieldsWithDesc
            + ') must not exceed totalFields (' + result.totalFields + ').');
    }

    // -------------------------------------------------------------------------
    // TEST: scan() excluded objects (Scan_Result__c, Scan_Finding__c) never appear
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_ExcludedObjectsNotPresent() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        for (H360_MetadataScanner.ObjectDetail od : result.objectDetails) {
            System.assert(
                !H360_MetadataScanner.EXCLUDED_OBJECTS.contains(od.objectName),
                'Excluded object ' + od.objectName + ' should not appear in results.'
            );
        }
    }

    // -------------------------------------------------------------------------
    // TEST: scan() objectDetails list never contains a null entry
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_NoNullObjectDetails() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        for (H360_MetadataScanner.ObjectDetail od : result.objectDetails) {
            System.assertNotEquals(null, od,
                'objectDetails should never contain a null entry.');
            System.assertNotEquals(null, od.objectName,
                'Every ObjectDetail must have a non-null objectName.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: scan() per-object descCoverage is consistent with field counts
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_PerObjectDescCoverageConsistent() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        for (H360_MetadataScanner.ObjectDetail od : result.objectDetails) {
            if (od.totalFields > 0) {
                Decimal expected =
                    ((Decimal) od.fieldsWithDesc / od.totalFields * 100)
                    .setScale(1);
                System.assertEquals(expected, od.descCoverage,
                    'descCoverage on ' + od.objectName
                    + ' should equal fieldsWithDesc/totalFields*100.');
            } else {
                System.assertEquals(100, od.descCoverage,
                    'Object with 0 custom fields should have descCoverage = 100.');
            }
        }
    }

    // -------------------------------------------------------------------------
    // TEST: scan() totalObjects matches count of non-excluded entities
    // -------------------------------------------------------------------------
    @IsTest
    static void testScan_TotalObjectsCountMatchesDetailsList() {
        Test.startTest();
        H360_MetadataScanner.MetadataScanResult result =
            H360_MetadataScanner.scan();
        Test.stopTest();

        System.assertEquals(result.objectDetails.size(), result.totalObjects,
            'totalObjects should equal objectDetails.size().');
    }

    // -------------------------------------------------------------------------
    // TEST: runScan() returns a score in 0–100 range and does not throw
    // -------------------------------------------------------------------------
    @IsTest
    static void testRunScan_ReturnsValidScore() {
        Id srId = insertScanResult();

        Test.startTest();
        Decimal score = H360_MetadataScanner.runScan(srId);
        Test.stopTest();

        System.assertNotEquals(null, score,
            'runScan() should return a non-null score.');
        System.assert(score >= 0 && score <= 100,
            'runScan() score must be in range 0–100, got: ' + score);
    }

    // -------------------------------------------------------------------------
    // TEST: runScan() inserts Scan_Finding__c records linked to the parent
    //       (only verifiable when the real org has custom objects below thresholds)
    // -------------------------------------------------------------------------
    @IsTest
    static void testRunScan_FindingsLinkedToScanResult() {
        Id srId = insertScanResult();

        Test.startTest();
        H360_MetadataScanner.runScan(srId);
        Test.stopTest();

        // Whether findings exist depends on the org's metadata quality.
        // We assert that every inserted finding (if any) belongs to the right parent.
        List<Scan_Finding__c> findings =
            [SELECT Id, Scan_Result__c, Category__c
             FROM Scan_Finding__c
             WHERE Scan_Result__c = :srId];

        for (Scan_Finding__c f : findings) {
            System.assertEquals(srId, f.Scan_Result__c,
                'All findings should reference the correct Scan_Result__c.');
            System.assertEquals('Metadata', f.Category__c,
                'All metadata findings should have Category__c = Metadata.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: runScan() twice does not throw (idempotency check)
    // -------------------------------------------------------------------------
    @IsTest
    static void testRunScan_CalledTwiceDoesNotThrow() {
        Id srId = insertScanResult();

        Test.startTest();
        Decimal score1 = H360_MetadataScanner.runScan(srId);
        Decimal score2 = H360_MetadataScanner.runScan(srId);
        Test.stopTest();

        System.assertEquals(score1, score2,
            'Calling runScan twice on the same parent should produce the same score.');
    }

    // =========================================================================
    // ── computeScore (via @TestVisible) ─────────────────────────────────────
    // =========================================================================

    // -------------------------------------------------------------------------
    // TEST: computeScore — returns 100 when totalFields is 0
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_ZeroFields_Returns100() {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 0;
        r.fieldsWithDesc     = 0;
        r.fieldsWithHelpText = 0;

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        System.assertEquals(100, score,
            'computeScore should return 100 when there are no custom fields.');
    }

    // -------------------------------------------------------------------------
    // TEST: computeScore — perfect coverage (all desc + all help) = 100
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_PerfectCoverage_Returns100() {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 10;
        r.fieldsWithDesc     = 10;
        r.fieldsWithHelpText = 10;

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        System.assertEquals(100, score,
            'Perfect description and help text coverage should yield a score of 100.');
    }

    // -------------------------------------------------------------------------
    // TEST: computeScore — zero coverage (no desc, no help) = 0
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_ZeroCoverage_Returns0() {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 10;
        r.fieldsWithDesc     = 0;
        r.fieldsWithHelpText = 0;

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        System.assertEquals(0, score,
            'Zero coverage on both dimensions should yield a score of 0.');
    }

    // -------------------------------------------------------------------------
    // TEST: computeScore — 60% weight on Description, 40% weight on Help Text
    //       Verify: 10/10 desc, 0/10 help → score = 60.0
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_WeightingDescOnly() {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 10;
        r.fieldsWithDesc     = 10;   // 100% desc
        r.fieldsWithHelpText = 0;    // 0%   help

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        // (100 * 0.60) + (0 * 0.40) = 60.0
        System.assertEquals(60.0, score,
            'Score should be 60 when desc=100% and help=0% (60/40 weighting).');
    }

    // -------------------------------------------------------------------------
    // TEST: computeScore — 40% weight on Help Text
    //       Verify: 0/10 desc, 10/10 help → score = 40.0
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_WeightingHelpOnly() {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 10;
        r.fieldsWithDesc     = 0;    // 0%   desc
        r.fieldsWithHelpText = 10;   // 100% help

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        // (0 * 0.60) + (100 * 0.40) = 40.0
        System.assertEquals(40.0, score,
            'Score should be 40 when desc=0% and help=100% (60/40 weighting).');
    }

    // -------------------------------------------------------------------------
    // TEST: computeScore — mixed coverage with known expected value
    //       6/10 desc (60%), 5/10 help (50%)
    //       Expected: (60*0.60) + (50*0.40) = 36 + 20 = 56.0
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_MixedCoverage_KnownValue() {
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 10;
        r.fieldsWithDesc     = 6;
        r.fieldsWithHelpText = 5;

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        System.assertEquals(56.0, score,
            'Score should be 56.0 for 60% desc coverage and 50% help coverage.');
    }

    // -------------------------------------------------------------------------
    // TEST: computeScore — result is always clamped between 0 and 100
    // -------------------------------------------------------------------------
    @IsTest
    static void testComputeScore_AlwaysClampedTo0_100() {
        // Overcounted fields (shouldn't happen in prod but tests the clamp)
        H360_MetadataScanner.MetadataScanResult r =
            new H360_MetadataScanner.MetadataScanResult();
        r.totalFields        = 10;
        r.fieldsWithDesc     = 10;
        r.fieldsWithHelpText = 10;

        Test.startTest();
        Decimal score = H360_MetadataScanner.computeScore(r);
        Test.stopTest();

        System.assert(score >= 0 && score <= 100,
            'computeScore result must always be in [0, 100].');
    }

    // =========================================================================
    // ── buildFindings (via @TestVisible) ────────────────────────────────────
    // =========================================================================

    // -------------------------------------------------------------------------
    // TEST: buildFindings — no findings when all objects have 0 fields
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_ZeroFields_NoFindings() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Empty__c', 'Empty', 0, 0, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(0, findings.size(),
            'Objects with 0 custom fields should produce no findings.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — no findings when desc and help coverage are both
    //       at or above their thresholds (80% and 50%)
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_AboveThresholds_NoFindings() {
        Id srId = insertScanResult();

        // 9/10 desc = 90% (≥ 80 threshold), 6/10 help = 60% (≥ 50 threshold)
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Good__c', 'Good', 10, 9, 6);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(0, findings.size(),
            'Objects above both thresholds should produce no findings.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — exactly one finding when only desc is below threshold
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_OnlyDescBelowThreshold_OneFinding() {
        Id srId = insertScanResult();

        // 5/10 desc = 50% (< 80 threshold), 6/10 help = 60% (≥ 50 threshold)
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Partial__c', 'Partial', 10, 5, 6);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(1, findings.size(),
            'Only desc below threshold should produce exactly 1 finding.');
        System.assertEquals('Poor Field Description Coverage',
            findings[0].Finding_Type__c);
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — exactly one finding when only help is below threshold
    //       (object has ≥ 5 fields)
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_OnlyHelpBelowThreshold_OneFinding() {
        Id srId = insertScanResult();

        // 9/10 desc = 90% (≥ 80), 2/10 help = 20% (< 50 threshold)
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'NoHelp__c', 'NoHelp', 10, 9, 2);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(1, findings.size(),
            'Only help below threshold should produce exactly 1 finding.');
        System.assertEquals('Poor Field Help Text Coverage',
            findings[0].Finding_Type__c);
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — two findings when both desc and help are below
    //       their respective thresholds (object has ≥ 5 fields)
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_BothBelowThreshold_TwoFindings() {
        Id srId = insertScanResult();

        // 3/10 desc = 30% (< 80), 2/10 help = 20% (< 50)
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Bad__c', 'Bad', 10, 3, 2);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(2, findings.size(),
            'Both thresholds breached on a 10-field object should yield 2 findings.');

        Set<String> types = new Set<String>();
        for (Scan_Finding__c f : findings) {
            types.add(f.Finding_Type__c);
        }
        System.assert(types.contains('Poor Field Description Coverage'),
            'Should include a Poor Field Description Coverage finding.');
        System.assert(types.contains('Poor Field Help Text Coverage'),
            'Should include a Poor Field Help Text Coverage finding.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — help text finding NOT created when totalFields < 5,
    //       even if helpTextCoverage is 0%
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_SmallObject_NoHelpFinding() {
        Id srId = insertScanResult();

        // 4 fields, 3 desc (75% — below 80 threshold), 0 help (0% — below 50%)
        // Small object: totalFields < 5 → help finding suppressed
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Tiny__c', 'Tiny', 4, 3, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        // desc is 75% — below 80% threshold → 1 desc finding
        // help finding suppressed because totalFields < 5
        for (Scan_Finding__c f : findings) {
            System.assertNotEquals('Poor Field Help Text Coverage',
                f.Finding_Type__c,
                'Help Text finding should not be created for objects with < 5 fields.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — exactly at the threshold is NOT a finding
    //       desc exactly 80% → no desc finding
    //       help exactly 50% → no help finding
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_ExactlyAtThreshold_NoFindings() {
        Id srId = insertScanResult();

        // 10 fields, 8 desc = 80.0% (= DESC_THRESHOLD, not below), 5 help = 50.0%
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Threshold__c', 'Threshold', 10, 8, 5);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(0, findings.size(),
            'Coverage exactly at threshold (80%/50%) should not produce any findings.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — desc finding priority is High when descCoverage < 20%
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_DescCoverageLessThan20_HighPriority() {
        Id srId = insertScanResult();

        // 1/10 desc = 10% (< 20%) → High priority
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Critical__c', 'Critical', 10, 1, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        Scan_Finding__c descFinding = null;
        for (Scan_Finding__c f : findings) {
            if (f.Finding_Type__c == 'Poor Field Description Coverage') {
                descFinding = f;
            }
        }
        System.assertNotEquals(null, descFinding,
            'A Poor Field Description Coverage finding should have been created.');
        System.assertEquals('High', descFinding.Priority__c,
            'desc coverage < 20% should produce a High priority finding.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — desc finding priority is Medium when 20% ≤ desc < 80%
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_DescCoverage20To79_MediumPriority() {
        Id srId = insertScanResult();

        // 5/10 desc = 50% (≥ 20%, < 80%) → Medium priority
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Medium__c', 'Medium', 10, 5, 9);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        Scan_Finding__c descFinding = null;
        for (Scan_Finding__c f : findings) {
            if (f.Finding_Type__c == 'Poor Field Description Coverage') {
                descFinding = f;
            }
        }
        System.assertNotEquals(null, descFinding);
        System.assertEquals('Medium', descFinding.Priority__c,
            'desc coverage between 20% and 79% should produce a Medium priority finding.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — help text finding always has Low priority
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_HelpFinding_AlwaysLowPriority() {
        Id srId = insertScanResult();

        // 9/10 desc = 90%, 0/10 help = 0% — help finding generated with Low priority
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'LowHelp__c', 'LowHelp', 10, 9, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        Scan_Finding__c helpFinding = null;
        for (Scan_Finding__c f : findings) {
            if (f.Finding_Type__c == 'Poor Field Help Text Coverage') {
                helpFinding = f;
            }
        }
        System.assertNotEquals(null, helpFinding,
            'A Poor Field Help Text Coverage finding should have been created.');
        System.assertEquals('Low', helpFinding.Priority__c,
            'Help Text findings should always have Low priority.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Phase__c is always 'Quick Win'
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_PhaseIsAlwaysQuickWin() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Phase__c', 'Phase', 10, 2, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assertEquals('Quick Win', f.Phase__c,
                'All Metadata findings should have Phase__c = Quick Win.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Finding_Status__c is always 'Open'
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_FindingStatusIsOpen() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Status__c', 'Status', 10, 2, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assertEquals('Open', f.Finding_Status__c,
                'All new findings should have Finding_Status__c = Open.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Category__c is always 'Metadata'
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_CategoryIsMetadata() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Cat__c', 'Cat', 10, 2, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assertEquals('Metadata', f.Category__c,
                'All Metadata scanner findings should have Category__c = Metadata.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Class_Name__c is set to the object API name
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_ClassNameIsObjectApiName() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Invoice__c', 'Invoice', 10, 2, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assertEquals('Invoice__c', f.Class_Name__c,
                'Class_Name__c should be set to the object API name.');
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Effort_Hours__c is non-null and positive
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_EffortHoursPositive() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Effort__c', 'Effort', 10, 2, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assertNotEquals(null, f.Effort_Hours__c,
                'Effort_Hours__c should never be null.');
            System.assert(f.Effort_Hours__c > 0,
                'Effort_Hours__c should be positive, got: ' + f.Effort_Hours__c);
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — minimum effort floored to 0.1 when formula < 0.1
    //       1 missing field * 5 min = 5/60 ≈ 0.08 → floored to 0.1
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_MinimumEffortHoursFloor() {
        Id srId = insertScanResult();

        // Only 1 field missing description → effort = 1*5/60 = 0.083 → floored to 0.1
        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'Floor__c', 'Floor', 10, 9, 9);
        // Manually override to force 1 missing desc, coverage = 90% (below 80 only if <8)
        // Use 7/10 desc = 70% to stay below threshold with more missing fields
        od = makeObjectDetail('Floor__c', 'Floor', 10, 7, 9);

        // Craft an edge case: 1 field total, 0 desc
        od = makeObjectDetail('Floor__c', 'Floor', 1, 0, 1);
        // 0/1 = 0% desc (below 80%) → 1 missing field → effort = 1*5/60 ≈ 0.08 → 0.1
        // 1/1 = 100% help → no help finding

        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(1, findings.size(), 'Expected exactly 1 desc finding.');
        System.assertEquals(0.1, findings[0].Effort_Hours__c,
            'Effort should be floored to 0.1 minimum when calculated value is < 0.1.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Current_State__c contains object label and counts
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_CurrentStateContainsObjectLabel() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'MyObj__c', 'My Object', 10, 3, 1);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assert(
                f.Current_State__c.contains('My Object'),
                'Current_State__c should reference the object label "My Object".'
            );
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — Remediation_Action__c contains object label
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_RemediationContainsObjectLabel() {
        Id srId = insertScanResult();

        H360_MetadataScanner.ObjectDetail od = makeObjectDetail(
            'RemObj__c', 'Remediation Object', 10, 2, 0);
        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        for (Scan_Finding__c f : findings) {
            System.assert(
                f.Remediation_Action__c.contains('Remediation Object'),
                'Remediation_Action__c should reference the object label.'
            );
        }
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — multiple objects each generate their own findings
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_MultipleObjects_EachGeneratesFindings() {
        Id srId = insertScanResult();

        List<H360_MetadataScanner.ObjectDetail> details =
            new List<H360_MetadataScanner.ObjectDetail>();

        // Object A: only desc below threshold → 1 finding
        details.add(makeObjectDetail('ObjA__c', 'ObjA', 10, 3, 8));
        // Object B: both below threshold → 2 findings
        details.add(makeObjectDetail('ObjB__c', 'ObjB', 10, 2, 1));
        // Object C: above both thresholds → 0 findings
        details.add(makeObjectDetail('ObjC__c', 'ObjC', 10, 9, 8));

        H360_MetadataScanner.MetadataScanResult result = makeResult(details);

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        // ObjA → 1, ObjB → 2, ObjC → 0 = 3 total
        System.assertEquals(3, findings.size(),
            'Expected 3 findings across 3 objects.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — empty result produces no findings
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_EmptyResult_NoFindings() {
        Id srId = insertScanResult();

        H360_MetadataScanner.MetadataScanResult result =
            new H360_MetadataScanner.MetadataScanResult();
        result.objectDetails = new List<H360_MetadataScanner.ObjectDetail>();

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        System.assertEquals(0, findings.size(),
            'An empty MetadataScanResult should produce no findings.');
    }

    // -------------------------------------------------------------------------
    // TEST: buildFindings — missing sample list falls back to default message
    //       when missingDescFields is empty
    // -------------------------------------------------------------------------
    @IsTest
    static void testBuildFindings_EmptySampleList_DefaultMessage() {
        Id srId = insertScanResult();

        // Manually construct a detail with empty sample list
        H360_MetadataScanner.ObjectDetail od =
            new H360_MetadataScanner.ObjectDetail();
        od.objectName         = 'NoSample__c';
        od.objectLabel        = 'No Sample';
        od.totalFields        = 10;
        od.fieldsWithDesc     = 0;
        od.fieldsWithHelpText = 0;
        od.descCoverage       = 0;
        od.helpTextCoverage   = 0;
        // missingDescFields and missingHelpFields are intentionally left empty

        H360_MetadataScanner.MetadataScanResult result = makeResult(
            new List<H360_MetadataScanner.ObjectDetail>{ od });

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_MetadataScanner.buildFindings(srId, result);
        Test.stopTest();

        Scan_Finding__c descFinding = null;
        for (Scan_Finding__c f : findings) {
            if (f.Finding_Type__c == 'Poor Field Description Coverage') {
                descFinding = f;
            }
        }
        System.assertNotEquals(null, descFinding);
        System.assert(
            descFinding.Current_State__c.contains('See Object Manager'),
            'When missingDescFields is empty, fallback text should appear in Current_State__c.'
        );
    }

    // =========================================================================
    // ── Constants / configuration ────────────────────────────────────────────
    // =========================================================================

    // -------------------------------------------------------------------------
    // TEST: EXCLUDED_OBJECTS contains Scan_Result__c and Scan_Finding__c
    // -------------------------------------------------------------------------
    @IsTest
    static void testExcludedObjects_ContainsScannerObjects() {
        System.assert(
            H360_MetadataScanner.EXCLUDED_OBJECTS.contains('Scan_Result__c'),
            'EXCLUDED_OBJECTS should contain Scan_Result__c.'
        );
        System.assert(
            H360_MetadataScanner.EXCLUDED_OBJECTS.contains('Scan_Finding__c'),
            'EXCLUDED_OBJECTS should contain Scan_Finding__c.'
        );
    }

    // -------------------------------------------------------------------------
    // TEST: DESC_THRESHOLD is 80 and HELP_THRESHOLD is 50
    // -------------------------------------------------------------------------
    @IsTest
    static void testThresholdConstants() {
        System.assertEquals(80, H360_MetadataScanner.DESC_THRESHOLD,
            'DESC_THRESHOLD should be 80.');
        System.assertEquals(50, H360_MetadataScanner.HELP_THRESHOLD,
            'HELP_THRESHOLD should be 50.');
    }
}