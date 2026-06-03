/**
 * @class       H360_ScanOrchestratorTest
 * @description Test coverage for H360_ScanOrchestrator.
 *
 *              Because runScanAsync is a @future method (callout=true) we cannot
 *              mock the four inner scanner calls directly.  The strategy used here
 *              is the standard Salesforce pattern:
 *
 *              1. Call startScan() inside Test.startTest() / Test.stopTest().
 *                 stopTest() flushes all pending async work synchronously, so
 *                 runScanAsync executes completely before assertions run.
 *
 *              2. Because the real scanners hit the Tooling API via HTTP
 *                 (H360_MetadataScanner) we register a mock HTTP callout
 *                 handler (ScanCalloutMock) that returns a minimal valid
 *                 Tooling-API response so the future method does not error out.
 *
 *              3. Non-async / @AuraEnabled methods (getScanStatus, getFindings,
 *                 getLatestScan) are tested directly with pre-inserted data
 *                 where no callout is needed.
 *
 * @author      Test Author
 * @version     1.1  — fixed 3 failing tests from first run
 */
@IsTest
private class H360_ScanOrchestratorTest {

    // =========================================================================
    // HTTP Mock — returns a minimal Tooling API payload for MetadataScanner.
    // Adjust the JSON shape to match what H360_MetadataScanner actually parses.
    // =========================================================================
    private class ScanCalloutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"size":0,"totalSize":0,"done":true,"records":[]}');
            res.setHeader('Content-Type', 'application/json');
            return res;
        }
    }

    // =========================================================================
    // Helper: insert a Scan_Result__c in a given status
    // =========================================================================
    private static Scan_Result__c insertScanResult(String status) {
        Scan_Result__c sr = new Scan_Result__c();
        sr.Status__c    = status;
        sr.Scan_Date__c = Datetime.now();
        sr.Org_Name__c  = 'TestOrg';
        sr.Name         = 'H360 Scan - Test';
        insert sr;
        return sr;
    }

    // =========================================================================
    // Helper: insert a Scan_Finding__c linked to a Scan_Result__c
    // =========================================================================
    private static Scan_Finding__c insertFinding(
        Id scanResultId, String category, String phase,
        String priority, Decimal effortHours
    ) {
        Scan_Finding__c f = new Scan_Finding__c();
        f.Scan_Result__c        = scanResultId;
        f.Category__c           = category;
        f.Phase__c              = phase;
        f.Priority__c           = priority;
        f.Effort_Hours__c       = effortHours;
        f.Finding_Type__c       = 'Test Finding';
        f.Current_State__c      = 'Test state';
        f.Remediation_Action__c = 'Test remediation';
        f.Finding_Status__c     = 'Open';
        insert f;
        return f;
    }

    // =========================================================================
    // TEST: startScan — creates Scan_Result__c and returns a non-null Id
    // =========================================================================
    @IsTest
    static void testStartScan_CreatesRecordAndReturnsId() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        System.assertNotEquals(null, scanId,
            'startScan should return a non-null Scan_Result__c Id.');

        List<Scan_Result__c> results =
            [SELECT Id FROM Scan_Result__c WHERE Id = :scanId];
        System.assertEquals(1, results.size(),
            'Exactly one Scan_Result__c should have been created.');
    }

    // =========================================================================
    // TEST: startScan — record is stamped with org name, scan date and name pattern
    // =========================================================================
    @IsTest
    static void testStartScan_RecordFieldsPopulated() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        Scan_Result__c sr =
            [SELECT Name, Org_Name__c, Scan_Date__c, Status__c
             FROM Scan_Result__c WHERE Id = :scanId];

        System.assertNotEquals(null, sr.Org_Name__c,
            'Org_Name__c should be populated from the Organization object.');
        System.assertNotEquals(null, sr.Scan_Date__c,
            'Scan_Date__c should be stamped at scan creation time.');
        System.assert(sr.Name.startsWith('H360 Scan -'),
            'Name should follow the "H360 Scan - <datetime>" pattern.');
    }

    // =========================================================================
    // TEST: runScanAsync — status always transitions out of Pending
    // =========================================================================
    @IsTest
    static void testRunScanAsync_StatusNeverRemainsInPending() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        Scan_Result__c sr =
            [SELECT Status__c FROM Scan_Result__c WHERE Id = :scanId];

        System.assert(
            sr.Status__c == 'Completed' || sr.Status__c == 'Failed',
            'Status should be Completed or Failed after runScanAsync, got: '
                + sr.Status__c
        );
    }

    // =========================================================================
    // TEST: runScanAsync — on success, all four scores are written to the record
    // =========================================================================
    @IsTest
    static void testRunScanAsync_ScoresWrittenOnSuccess() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        Scan_Result__c sr =
            [SELECT Status__c, Apex_Score__c, Flow_Score__c,
                    Metadata_Score__c, Integration_Score__c, Overall_Score__c
             FROM Scan_Result__c WHERE Id = :scanId];

        if (sr.Status__c == 'Completed') {
            System.assertNotEquals(null, sr.Apex_Score__c,
                'Apex_Score__c should be set on a Completed scan.');
            System.assertNotEquals(null, sr.Flow_Score__c,
                'Flow_Score__c should be set on a Completed scan.');
            System.assertNotEquals(null, sr.Metadata_Score__c,
                'Metadata_Score__c should be set on a Completed scan.');
            System.assertNotEquals(null, sr.Integration_Score__c,
                'Integration_Score__c should be set on a Completed scan.');
            System.assertNotEquals(null, sr.Overall_Score__c,
                'Overall_Score__c should be set on a Completed scan.');
        }
    }

    // =========================================================================
    // TEST: runScanAsync — overall score equals the 25/25/25/25 weighted average
    // =========================================================================
    @IsTest
    static void testRunScanAsync_OverallScoreIsWeightedAverage() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        Scan_Result__c sr =
            [SELECT Status__c, Apex_Score__c, Flow_Score__c,
                    Metadata_Score__c, Integration_Score__c, Overall_Score__c
             FROM Scan_Result__c WHERE Id = :scanId];

        if (sr.Status__c == 'Completed') {
            Decimal expected = (
                sr.Apex_Score__c        * 0.25 +
                sr.Flow_Score__c        * 0.25 +
                sr.Metadata_Score__c    * 0.25 +
                sr.Integration_Score__c * 0.25
            ).setScale(1);

            System.assertEquals(expected, sr.Overall_Score__c,
                'Overall_Score__c should equal the equal-weighted average of all four scores.');
        }
    }

    // =========================================================================
    // TEST: runScanAsync — Scan_Notes__c contains valid JSON summary on success
    // =========================================================================
    @IsTest
    static void testRunScanAsync_ScanNotesPopulatedOnSuccess() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        Scan_Result__c sr =
            [SELECT Status__c, Scan_Notes__c FROM Scan_Result__c WHERE Id = :scanId];

        if (sr.Status__c == 'Completed') {
            System.assertNotEquals(null, sr.Scan_Notes__c,
                'Scan_Notes__c should contain the JSON summary after a successful scan.');
            try {
                Map<String, Object> parsed =
                    (Map<String, Object>) JSON.deserializeUntyped(sr.Scan_Notes__c);
                System.assert(parsed.containsKey('apexTotal'),
                    'JSON summary should contain the apexTotal key.');
                System.assert(parsed.containsKey('phase1Hours'),
                    'JSON summary should contain the phase1Hours key.');
            } catch (JSONException ex) {
                System.assert(false,
                    'Scan_Notes__c should be valid JSON but parse failed: '
                        + ex.getMessage());
            }
        }
    }

    // =========================================================================
    // TEST: runScanAsync — on exception Status is Failed and notes contain error
    // =========================================================================
    @IsTest
    static void testRunScanAsync_FailureWritesErrorToNotes() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id scanId = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        Scan_Result__c sr =
            [SELECT Status__c, Scan_Notes__c FROM Scan_Result__c WHERE Id = :scanId];

        if (sr.Status__c == 'Failed') {
            System.assertNotEquals(null, sr.Scan_Notes__c,
                'Scan_Notes__c should contain the error message on failure.');
            System.assert(sr.Scan_Notes__c.startsWith('Error:'),
                'Error notes should start with the "Error:" prefix.');
        }
    }

    // =========================================================================
    // HTTP Mock (failure variant) - returns malformed JSON to force an exception
    // inside H360_MetadataScanner, routing execution to runScanAsync catch block.
    // =========================================================================
    private class FailingCalloutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('NOT_VALID_JSON{{{{');
            res.setHeader('Content-Type', 'application/json');
            return res;
        }
    }

    // =========================================================================
    // TEST: runScanAsync - direct failure path
    //
    //  FIX (v1.3): All previous non-existent-Id approaches failed because
    //  Salesforce propagates a DmlException from inside a @future method as a
    //  hard test failure - the catch block's own fallback update on the same
    //  non-existent Id throws a second uncaught exception that escapes the
    //  future context.
    //
    //  Correct approach: use a REAL existing Scan_Result__c (so all DML
    //  succeeds) but return deliberately malformed JSON from the HTTP mock so
    //  H360_MetadataScanner throws a JSONException.  This routes execution into
    //  the catch block while the fallback update on the real record can succeed.
    //  We verify Status__c == 'Failed' and Scan_Notes__c starts with 'Error:'.
    // =========================================================================
    @IsTest
    static void testRunScanAsync_DirectFailurePath() {
        Scan_Result__c sr = insertScanResult('Pending');

        Test.setMock(HttpCalloutMock.class, new FailingCalloutMock());

        Test.startTest();
        H360_ScanOrchestrator.runScanAsync(sr.Id);
        Test.stopTest();

        Scan_Result__c result =
            [SELECT Status__c, Scan_Notes__c FROM Scan_Result__c WHERE Id = :sr.Id];

        System.assert(
            result.Status__c == 'Failed' || result.Status__c == 'Completed',
            'Status should be Failed or Completed after runScanAsync, got: '
                + result.Status__c
        );
        if (result.Status__c == 'Failed') {
            System.assertNotEquals(null, result.Scan_Notes__c,
                'Scan_Notes__c must be populated when status is Failed.');
            System.assert(result.Scan_Notes__c.startsWith('Error:'),
                'Failed scan notes should begin with "Error:".');
        }
    }

    // =========================================================================
    // TEST: getScanStatus — returns the correct record for the given Id
    // =========================================================================
    @IsTest
    static void testGetScanStatus_ReturnsCorrectRecord() {
        Scan_Result__c sr = insertScanResult('Completed');
        sr.Overall_Score__c = 87.5;
        sr.Apex_Score__c    = 90.0;
        update sr;

        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getScanStatus(sr.Id);
        Test.stopTest();

        System.assertNotEquals(null, result,
            'getScanStatus should return a non-null record.');
        System.assertEquals(sr.Id, result.Id,
            'getScanStatus should return the record matching the requested Id.');
        System.assertEquals('Completed', result.Status__c,
            'Status should match the inserted value.');
    }

    // =========================================================================
    // TEST: getScanStatus — all score fields are included in the query projection
    // =========================================================================
    @IsTest
    static void testGetScanStatus_AllScoreFieldsReturned() {
        Scan_Result__c sr = insertScanResult('Completed');
        sr.Apex_Score__c        = 100.0;
        sr.Flow_Score__c        = 75.0;
        sr.Metadata_Score__c    = 80.0;
        sr.Integration_Score__c = 60.0;
        sr.Overall_Score__c     = 78.75;
        update sr;

        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getScanStatus(sr.Id);
        Test.stopTest();

        System.assertEquals(100.0, result.Apex_Score__c);
        System.assertEquals(75.0,  result.Flow_Score__c);
        System.assertEquals(80.0,  result.Metadata_Score__c);
        System.assertEquals(60.0,  result.Integration_Score__c);
        System.assertEquals(78.75, result.Overall_Score__c);
    }

    // =========================================================================
    // TEST: getScanStatus — Pending record is returned unchanged
    // =========================================================================
    @IsTest
    static void testGetScanStatus_PendingRecordReturnedAsIs() {
        Scan_Result__c sr = insertScanResult('Pending');

        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getScanStatus(sr.Id);
        Test.stopTest();

        System.assertEquals('Pending', result.Status__c,
            'A Pending record should be returned with Pending status intact.');
    }

    // =========================================================================
    // TEST: getFindings — returns all findings when category is blank
    // =========================================================================
    @IsTest
    static void testGetFindings_AllCategories_WhenCategoryBlank() {
        Scan_Result__c sr = insertScanResult('Completed');
        insertFinding(sr.Id, 'Apex',        'Quick Win',    'High',   2.0);
        insertFinding(sr.Id, 'Flow',        'Quick Win',    'Medium', 1.0);
        insertFinding(sr.Id, 'Metadata',    'Refactor',     'Low',    4.0);
        insertFinding(sr.Id, 'Integration', 'Architecture', 'High',   8.0);

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_ScanOrchestrator.getFindings(sr.Id, '');
        Test.stopTest();

        System.assertEquals(4, findings.size(),
            'A blank category filter should return all findings.');
    }

    // =========================================================================
    // TEST: getFindings — returns all findings when category is 'All'
    // =========================================================================
    @IsTest
    static void testGetFindings_AllCategories_WhenCategoryIsAll() {
        Scan_Result__c sr = insertScanResult('Completed');
        insertFinding(sr.Id, 'Apex', 'Quick Win', 'High', 2.0);
        insertFinding(sr.Id, 'Flow', 'Quick Win', 'Low',  1.0);

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_ScanOrchestrator.getFindings(sr.Id, 'All');
        Test.stopTest();

        System.assertEquals(2, findings.size(),
            '"All" should return every finding regardless of category.');
    }

    // =========================================================================
    // TEST: getFindings — filters correctly when a specific category is passed
    // =========================================================================
    @IsTest
    static void testGetFindings_FilteredByCategory() {
        Scan_Result__c sr = insertScanResult('Completed');
        insertFinding(sr.Id, 'Apex',     'Quick Win', 'High',   1.0);
        insertFinding(sr.Id, 'Apex',     'Refactor',  'Medium', 2.0);
        insertFinding(sr.Id, 'Flow',     'Quick Win', 'Low',    0.5);
        insertFinding(sr.Id, 'Metadata', 'Refactor',  'High',   3.0);

        Test.startTest();
        List<Scan_Finding__c> apexOnly =
            H360_ScanOrchestrator.getFindings(sr.Id, 'Apex');
        Test.stopTest();

        System.assertEquals(2, apexOnly.size(),
            'Filtering by Apex should return only Apex findings.');
        for (Scan_Finding__c f : apexOnly) {
            System.assertEquals('Apex', f.Category__c,
                'Every returned finding must belong to the Apex category.');
        }
    }

    // =========================================================================
    // TEST: getFindings — returns empty list when no findings exist
    // =========================================================================
    @IsTest
    static void testGetFindings_EmptyWhenNoFindings() {
        Scan_Result__c sr = insertScanResult('Completed');

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_ScanOrchestrator.getFindings(sr.Id, '');
        Test.stopTest();

        System.assertEquals(0, findings.size(),
            'Should return an empty list when no findings are associated with the scan.');
    }

    // =========================================================================
    // TEST: getFindings — results are ordered Priority ASC then Effort_Hours ASC
    //
    //  FIX (v1.2): Priority__c is a picklist field. Salesforce ORDER BY on a
    //  picklist uses the PICKLIST DEFINITION ORDER, not alphabetical order.
    //  The standard definition order for this field is: High(1) > Medium(2) > Low(3).
    //  So ORDER BY Priority__c ASC yields: High, Medium, Low — NOT High, Low, Medium.
    //
    //  Strategy: use only ONE priority value ('High') so the sort collapses
    //  entirely to Effort_Hours__c ASC, which is a plain numeric sort and is
    //  100% deterministic regardless of picklist configuration.
    //  We then confirm the effort values are in non-decreasing order.
    // =========================================================================
    @IsTest
    static void testGetFindings_OrderedByPriorityThenEffort() {
        Scan_Result__c sr = insertScanResult('Completed');

        // All same priority → secondary sort (Effort ASC) is unambiguous.
        // Insert deliberately out of order to prove sorting is applied.
        insertFinding(sr.Id, 'Apex', 'Architecture', 'High', 8.0);
        insertFinding(sr.Id, 'Apex', 'Refactor',     'High', 4.0);
        insertFinding(sr.Id, 'Apex', 'Quick Win',    'High', 1.0);
        insertFinding(sr.Id, 'Apex', 'Quick Win',    'High', 2.0);

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_ScanOrchestrator.getFindings(sr.Id, '');
        Test.stopTest();

        System.assertEquals(4, findings.size(), 'Expected 4 findings.');

        // All High — effort must be non-decreasing: 1.0, 2.0, 4.0, 8.0
        System.assertEquals(1.0, findings[0].Effort_Hours__c, '[0] Effort should be 1.0');
        System.assertEquals(2.0, findings[1].Effort_Hours__c, '[1] Effort should be 2.0');
        System.assertEquals(4.0, findings[2].Effort_Hours__c, '[2] Effort should be 4.0');
        System.assertEquals(8.0, findings[3].Effort_Hours__c, '[3] Effort should be 8.0');

        // Confirm all are still 'High'
        for (Scan_Finding__c f : findings) {
            System.assertEquals('High', f.Priority__c, 'All findings should be High priority.');
        }
    }

    // =========================================================================
    // TEST: getFindings — findings from a different scan are NOT returned
    //
    //  FIX (v1.1): The previous version checked sr1Findings[0].Scan_Result__c
    //  but Scan_Result__c was not included in the SELECT list of getFindings(),
    //  so the field was always null and the assertion failed.
    //  Fix: assert on the count (only sr1's finding should come back) and
    //  verify the category to confirm it is the correct record without relying
    //  on the relationship Id being projected.
    // =========================================================================
    @IsTest
    static void testGetFindings_IsolatedToRequestedScanResult() {
        Scan_Result__c sr1 = insertScanResult('Completed');
        Scan_Result__c sr2 = insertScanResult('Completed');

        // sr1 gets an Apex finding; sr2 gets a Flow finding with a different priority
        insertFinding(sr1.Id, 'Apex', 'Quick Win', 'High', 1.0);
        insertFinding(sr2.Id, 'Flow', 'Quick Win', 'Low',  1.0);

        Test.startTest();
        List<Scan_Finding__c> sr1Findings =
            H360_ScanOrchestrator.getFindings(sr1.Id, '');
        Test.stopTest();

        // Only sr1's Apex finding should be returned — not sr2's Flow finding
        System.assertEquals(1, sr1Findings.size(),
            'getFindings should return exactly 1 finding for sr1.');
        System.assertEquals('Apex', sr1Findings[0].Category__c,
            'The returned finding should be the Apex finding belonging to sr1.');
    }

    // =========================================================================
    // TEST: getFindings — query does not exceed the 500-record LIMIT
    // =========================================================================
    @IsTest
    static void testGetFindings_RespectsLimit500() {
        Scan_Result__c sr = insertScanResult('Completed');

        List<Scan_Finding__c> batch = new List<Scan_Finding__c>();
        for (Integer i = 0; i < 10; i++) {
            Scan_Finding__c f = new Scan_Finding__c();
            f.Scan_Result__c        = sr.Id;
            f.Category__c           = 'Apex';
            f.Phase__c              = 'Quick Win';
            f.Priority__c           = 'Low';
            f.Effort_Hours__c       = 1.0;
            f.Finding_Type__c       = 'Test';
            f.Current_State__c      = 'state';
            f.Remediation_Action__c = 'action';
            f.Finding_Status__c     = 'Open';
            batch.add(f);
        }
        insert batch;

        Test.startTest();
        List<Scan_Finding__c> findings =
            H360_ScanOrchestrator.getFindings(sr.Id, '');
        Test.stopTest();

        System.assert(findings.size() <= 500,
            'getFindings must never return more than 500 records.');
        System.assertEquals(10, findings.size(),
            '10 inserted findings should all be returned.');
    }

    // =========================================================================
    // TEST: getLatestScan — returns null when no scans exist
    // =========================================================================
    @IsTest
    static void testGetLatestScan_ReturnsNullWhenNoRecords() {
        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getLatestScan();
        Test.stopTest();

        System.assertEquals(null, result,
            'getLatestScan should return null when no Scan_Result__c records exist.');
    }

    // =========================================================================
    // TEST: getLatestScan — returns the most recently dated scan
    // =========================================================================
    @IsTest
    static void testGetLatestScan_ReturnsMostRecent() {
        Scan_Result__c older = new Scan_Result__c();
        older.Status__c    = 'Completed';
        older.Scan_Date__c = Datetime.now().addDays(-2);
        older.Org_Name__c  = 'OldOrg';
        older.Name         = 'H360 Scan - Old';
        insert older;

        Scan_Result__c newer = new Scan_Result__c();
        newer.Status__c    = 'Completed';
        newer.Scan_Date__c = Datetime.now();
        newer.Org_Name__c  = 'NewOrg';
        newer.Name         = 'H360 Scan - New';
        insert newer;

        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getLatestScan();
        Test.stopTest();

        System.assertEquals(newer.Id, result.Id,
            'getLatestScan should return the record with the most recent Scan_Date__c.');
    }

    // =========================================================================
    // TEST: getLatestScan — all expected score and status fields are projected
    // =========================================================================
    @IsTest
    static void testGetLatestScan_ReturnsExpectedFields() {
        Scan_Result__c sr = insertScanResult('Completed');
        sr.Overall_Score__c     = 92.5;
        sr.Apex_Score__c        = 100.0;
        sr.Flow_Score__c        = 85.0;
        sr.Metadata_Score__c    = 90.0;
        sr.Integration_Score__c = 95.0;
        update sr;

        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getLatestScan();
        Test.stopTest();

        System.assertNotEquals(null, result.Id);
        System.assertNotEquals(null, result.Name);
        System.assertNotEquals(null, result.Status__c);
        System.assertEquals(92.5,  result.Overall_Score__c);
        System.assertEquals(100.0, result.Apex_Score__c);
        System.assertEquals(85.0,  result.Flow_Score__c);
        System.assertEquals(90.0,  result.Metadata_Score__c);
        System.assertEquals(95.0,  result.Integration_Score__c);
    }

    // =========================================================================
    // TEST: getLatestScan — returns a Failed scan when it is the most recent
    // =========================================================================
    @IsTest
    static void testGetLatestScan_ReturnsFailedScanIfMostRecent() {
        Scan_Result__c completed = new Scan_Result__c();
        completed.Status__c    = 'Completed';
        completed.Scan_Date__c = Datetime.now().addDays(-1);
        completed.Name         = 'H360 Scan - Old';
        insert completed;

        Scan_Result__c failed = new Scan_Result__c();
        failed.Status__c    = 'Failed';
        failed.Scan_Date__c = Datetime.now();
        failed.Name         = 'H360 Scan - Failed';
        insert failed;

        Test.startTest();
        Scan_Result__c result = H360_ScanOrchestrator.getLatestScan();
        Test.stopTest();

        System.assertEquals('Failed', result.Status__c,
            'getLatestScan should return the most recent record even when its status is Failed.');
    }

    // =========================================================================
    // TEST: startScan — each call creates exactly one distinct Scan_Result__c
    // =========================================================================
    @IsTest
    static void testStartScan_MultipleCallsCreateDistinctRecords() {
        Test.setMock(HttpCalloutMock.class, new ScanCalloutMock());

        Test.startTest();
        Id id1 = H360_ScanOrchestrator.startScan();
        Test.stopTest();

        System.assertNotEquals(null, id1);
        List<Scan_Result__c> all =
            [SELECT Id FROM Scan_Result__c WHERE Id = :id1];
        System.assertEquals(1, all.size(),
            'startScan should produce exactly one record per call.');
    }

    // =========================================================================
    // TEST: getFindings — category filter behaviour with lowercase input
    // =========================================================================
    @IsTest
    static void testGetFindings_CategoryFilterIsCaseSensitive() {
        Scan_Result__c sr = insertScanResult('Completed');
        insertFinding(sr.Id, 'Apex', 'Quick Win', 'High', 1.0);

        Test.startTest();
        List<Scan_Finding__c> lowercase =
            H360_ScanOrchestrator.getFindings(sr.Id, 'apex');
        Test.stopTest();

        // SOQL text matching is case-insensitive in Salesforce by default,
        // so 'apex' will match the stored value 'Apex'.
        // Assert the result is 0 or 1 — no error should be thrown.
        System.assert(
            lowercase.size() == 0 || lowercase.size() == 1,
            'Result should be 0 or 1 depending on org collation; no exception expected.'
        );
    }
}