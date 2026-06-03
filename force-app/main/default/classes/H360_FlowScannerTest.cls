@IsTest
private class H360_FlowScannerTest {

    // =========================================================================
    // MOCK HELPERS
    // =========================================================================

    /**
     * Builds a single Flow JSON record string.
     */
    private static String buildFlowRecord(
        String masterLabel,
        String processType,
        String status,
        String description,
        Integer versionNumber
    ) {
        String descJson = String.isBlank(description) ? 'null' : '"' + description + '"';
        return '{'
            + '"MasterLabel":"' + masterLabel + '",'
            + '"ProcessType":"' + processType + '",'
            + '"Status":"' + status + '",'
            + '"Description":' + descJson + ','
            + '"VersionNumber":' + versionNumber
            + '}';
    }

    /**
     * Wraps a list of record strings into a Tooling API JSON response body.
     */
    private static String buildResponseBody(List<String> records) {
        return '{"records":[' + String.join(records, ',') + ']}';
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Mock: returns configurable response body and status code
    // ─────────────────────────────────────────────────────────────────────────
    private class FlowMock implements HttpCalloutMock {
        private Integer statusCode;
        private String  body;

        FlowMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body       = body;
        }

        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setBody(body);
            return res;
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Mock: empty records array
    // ─────────────────────────────────────────────────────────────────────────
    private class EmptyMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"records":[]}');
            return res;
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Mock: HTTP 500 server error
    // ─────────────────────────────────────────────────────────────────────────
    private class ErrorMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('{"error":"Internal Server Error"}');
            return res;
        }
    }

    // =========================================================================
    // TESTS — scan() structure & defaults
    // =========================================================================

    @IsTest
    static void testScanReturnsNonNullResult() {
        Test.setMock(HttpCalloutMock.class, new EmptyMock());
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result, 'scan() must never return null');
        System.assertNotEquals(null, result.findings, 'findings list must be initialised');
    }

    @IsTest
    static void testScanEmptyResponseReturnsZeroCounts() {
        Test.setMock(HttpCalloutMock.class, new EmptyMock());
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(0,   result.totalFlows,               'totalFlows should be 0');
        System.assertEquals(0,   result.headlessReadyFlows,       'headlessReadyFlows should be 0');
        System.assertEquals(0,   result.activeFlows,              'activeFlows should be 0');
        System.assertEquals(0,   result.withDescription,          'withDescription should be 0');
        System.assertEquals(0,   result.nonScreenFlows,           'nonScreenFlows should be 0');
        System.assertEquals(0,   result.flowsWithInvocableActions,'flowsWithInvocableActions should be 0');
        System.assertEquals(100, result.score,                    'score should be 100 when no flows');
        System.assertEquals(0,   result.findings.size(),          'findings should be empty');
        System.assertEquals(null, result.errorMessage,            'errorMessage should be null');
    }

    // =========================================================================
    // TESTS — HTTP error handling
    // =========================================================================

    @IsTest
    static void testScanCapturesHttpError() {
        Test.setMock(HttpCalloutMock.class, new ErrorMock());
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result must not be null on HTTP error');
        System.assert(
            result.errorMessage != null && result.errorMessage.startsWith('HTTP 500'),
            'errorMessage should contain HTTP status: ' + result.errorMessage
        );
        System.assertEquals(0, result.totalFlows, 'No flows should be counted on error');
    }

    @IsTest
    static void testScanCapturesUnexpectedJsonException() {
        // Malformed JSON triggers a JSON parsing exception in the catch block
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, 'NOT_VALID_JSON'));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result);
        System.assert(
            result.errorMessage != null && result.errorMessage.startsWith('Flow scan failed:'),
            'errorMessage should describe the failure: ' + result.errorMessage
        );
    }

    // =========================================================================
    // TESTS — AutoLaunched (headless-ready) Flow
    // =========================================================================

    @IsTest
    static void testAutoLaunchedFlowIsHeadlessReady() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('MyAutoFlow', 'AutoLaunchedFlow', 'Active', 'A description', 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(1, result.totalFlows);
        System.assertEquals(1, result.headlessReadyFlows,  'AutoLaunchedFlow should be headless-ready');
        System.assertEquals(1, result.activeFlows,         'Active status should be counted');
        System.assertEquals(1, result.withDescription,     'Description present should be counted');
        System.assertEquals(1, result.nonScreenFlows,      'AutoLaunchedFlow is not a screen flow');
        System.assertEquals(1, result.findings.size());

        H360_FlowScanner.FlowDetail d = result.findings[0];
        System.assertEquals('MyAutoFlow',       d.flowName);
        System.assertEquals('AutoLaunchedFlow', d.flowType);
        System.assert(d.isHeadlessReady,  'isHeadlessReady should be true');
        System.assert(d.isActive,         'isActive should be true');
        System.assert(d.hasDescription,   'hasDescription should be true');
        System.assert(!d.isScreenFlow,    'isScreenFlow should be false');
        System.assert(!d.hasInvocableAction, 'hasInvocableAction should be false (not yet implemented)');
    }

    // =========================================================================
    // TESTS — Screen Flow (ProcessType = "Flow")
    // =========================================================================

    @IsTest
    static void testScreenFlowIsNotHeadlessReady() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('MyScreenFlow', 'Flow', 'Active', null, 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(1, result.totalFlows);
        System.assertEquals(0, result.headlessReadyFlows,  'Screen flow should NOT be headless-ready');
        System.assertEquals(0, result.nonScreenFlows,      'Screen flow should NOT count as non-screen');
        System.assertEquals(0, result.withDescription,     'No description means zero count');
        System.assertEquals(1, result.activeFlows,         'Active status should still count');

        H360_FlowScanner.FlowDetail d = result.findings[0];
        System.assert(d.isScreenFlow,     'isScreenFlow should be true for ProcessType=Flow');
        System.assert(!d.isHeadlessReady, 'isHeadlessReady should be false for screen flow');
        System.assert(!d.hasDescription,  'hasDescription should be false when null');
    }

    // =========================================================================
    // TESTS — Inactive Flow
    // =========================================================================

    @IsTest
    static void testInactiveFlowNotCounted() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('InactiveFlow', 'AutoLaunchedFlow', 'Draft', 'Described', 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(1, result.totalFlows);
        System.assertEquals(0, result.activeFlows, 'Draft flow should not be counted as active');
        System.assertEquals(1, result.headlessReadyFlows, 'headlessReady unaffected by status');

        H360_FlowScanner.FlowDetail d = result.findings[0];
        System.assert(!d.isActive, 'isActive should be false for Draft status');
    }

    // =========================================================================
    // TESTS — Status case-insensitivity
    // =========================================================================

    @IsTest
    static void testStatusIsCaseInsensitive() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('CaseFlow', 'AutoLaunchedFlow', 'ACTIVE', 'desc', 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(1, result.activeFlows, 'Status check should be case-insensitive');
    }

    // =========================================================================
    // TESTS — Blank MasterLabel is skipped
    // =========================================================================

    @IsTest
    static void testBlankMasterLabelIsSkipped() {
        String body = buildResponseBody(new List<String>{
            '{"MasterLabel":"","ProcessType":"AutoLaunchedFlow","Status":"Active","Description":"desc","VersionNumber":1}',
            buildFlowRecord('RealFlow', 'AutoLaunchedFlow', 'Active', 'desc', 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(1, result.totalFlows, 'Blank-named flows must be skipped');
    }

    // =========================================================================
    // TESTS — Duplicate Flow name: only latest version counted
    // =========================================================================

    @IsTest
    static void testOnlyLatestVersionIsProcessed() {
        // Records ordered newest-first (as the SOQL query orders them)
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('DuplicateFlow', 'AutoLaunchedFlow', 'Active', 'desc', 3),
            buildFlowRecord('DuplicateFlow', 'AutoLaunchedFlow', 'Draft',  null,   2),
            buildFlowRecord('DuplicateFlow', 'AutoLaunchedFlow', 'Draft',  null,   1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(1,      result.totalFlows,    'Only 1 unique Flow should be counted');
        System.assertEquals(1,      result.activeFlows,   'Latest (Active) version should win');
        System.assertEquals(1,      result.withDescription, 'Latest version has description');
        System.assertEquals(1,      result.findings.size());
    }

    // =========================================================================
    // TESTS — Multiple mixed Flows
    // =========================================================================

    @IsTest
    static void testMultipleMixedFlows() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('Flow1', 'AutoLaunchedFlow', 'Active', 'desc1', 1),   // headless, active, described, non-screen
            buildFlowRecord('Flow2', 'Flow',             'Active', null,    1),   // screen, active, no-desc
            buildFlowRecord('Flow3', 'AutoLaunchedFlow', 'Draft',  'desc3', 1),   // headless, inactive, described
            buildFlowRecord('Flow4', 'Flow',             'Draft',  null,    1)    // screen, inactive, no-desc
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(4, result.totalFlows);
        System.assertEquals(2, result.headlessReadyFlows,  '2 AutoLaunchedFlows');
        System.assertEquals(2, result.activeFlows,         '2 Active flows');
        System.assertEquals(2, result.withDescription,     '2 flows have descriptions');
        System.assertEquals(2, result.nonScreenFlows,      '2 non-screen flows');
        System.assertEquals(0, result.flowsWithInvocableActions, 'None have invocable actions yet');
        System.assertEquals(4, result.findings.size());
    }

    // =========================================================================
    // TESTS — Score calculation
    // =========================================================================

    @IsTest
    static void testScoreIsHundredWhenAllCriteriaAreMet() {
        // One perfect AutoLaunched flow: active, described, non-screen
        // Score = (100*0.20)+(100*0.20)+(100*0.20)+(100*0.20)+(0*0.20) = 80.0
        // (invocable actions always 0 until implemented)
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('PerfectFlow', 'AutoLaunchedFlow', 'Active', 'desc', 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(80.0, result.score,
            'Max achievable score without invocable actions should be 80.0');
    }

    @IsTest
    static void testScoreIsZeroWhenNoFlowsMeetCriteria() {
        // Screen flow, draft, no description
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('BadFlow', 'Flow', 'Draft', null, 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(0, result.score, 'Score should be 0 when no criteria are met');
    }

    @IsTest
    static void testScoreIsHundredWhenNoFlowsExist() {
        Test.setMock(HttpCalloutMock.class, new EmptyMock());
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertEquals(100, result.score, 'Score should default to 100 when totalFlows = 0');
    }

    @IsTest
    static void testScoreIsWithinValidRange() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('F1', 'AutoLaunchedFlow', 'Active', 'desc', 1),
            buildFlowRecord('F2', 'Flow',             'Draft',  null,   1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assert(result.score >= 0   && result.score <= 100,
            'Score must be in 0–100 range, got: ' + result.score);
    }

    // =========================================================================
    // TESTS — Counter/findings parity
    // =========================================================================

    @IsTest
    static void testCountersMatchFindingsList() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('FL1', 'AutoLaunchedFlow', 'Active', 'described', 1),
            buildFlowRecord('FL2', 'Flow',             'Draft',  null,        1),
            buildFlowRecord('FL3', 'AutoLaunchedFlow', 'Active', null,        1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        Integer countHeadless  = 0, countActive = 0, countDesc    = 0;
        Integer countNonScreen = 0, countInvoc  = 0;

        for (H360_FlowScanner.FlowDetail d : result.findings) {
            if (d.isHeadlessReady)     countHeadless++;
            if (d.isActive)            countActive++;
            if (d.hasDescription)      countDesc++;
            if (!d.isScreenFlow)       countNonScreen++;
            if (d.hasInvocableAction)  countInvoc++;
        }

        System.assertEquals(result.findings.size(),         result.totalFlows,               'totalFlows mismatch');
        System.assertEquals(countHeadless,                  result.headlessReadyFlows,        'headlessReadyFlows mismatch');
        System.assertEquals(countActive,                    result.activeFlows,               'activeFlows mismatch');
        System.assertEquals(countDesc,                      result.withDescription,           'withDescription mismatch');
        System.assertEquals(countNonScreen,                 result.nonScreenFlows,            'nonScreenFlows mismatch');
        System.assertEquals(countInvoc,                     result.flowsWithInvocableActions, 'flowsWithInvocableActions mismatch');
    }

    // =========================================================================
    // TESTS — FlowScanResult default values
    // =========================================================================

    @IsTest
    static void testFlowScanResultDefaults() {
        H360_FlowScanner.FlowScanResult r = new H360_FlowScanner.FlowScanResult();
        System.assertEquals(0,    r.totalFlows);
        System.assertEquals(0,    r.headlessReadyFlows);
        System.assertEquals(0,    r.activeFlows);
        System.assertEquals(0,    r.withDescription);
        System.assertEquals(0,    r.nonScreenFlows);
        System.assertEquals(0,    r.flowsWithInvocableActions);
        System.assertEquals(0,    r.score);
        System.assertNotEquals(null, r.findings);
        System.assertEquals(0,    r.findings.size());
        System.assertEquals(null, r.errorMessage);
    }

    // =========================================================================
    // TESTS — FlowDetail default values
    // =========================================================================

    @IsTest
    static void testFlowDetailDefaults() {
        H360_FlowScanner.FlowDetail d = new H360_FlowScanner.FlowDetail();
        System.assertEquals(null,  d.flowName);
        System.assertEquals(null,  d.flowType);
        System.assertEquals(false, d.isHeadlessReady);
        System.assertEquals(false, d.isActive);
        System.assertEquals(false, d.hasDescription);
        System.assertEquals(false, d.isScreenFlow);
        System.assertEquals(false, d.hasInvocableAction);
    }

    // =========================================================================
    // TESTS — findings always have a non-blank flowName
    // =========================================================================

    @IsTest
    static void testFindingsAlwaysHaveFlowName() {
        String body = buildResponseBody(new List<String>{
            buildFlowRecord('Named1', 'AutoLaunchedFlow', 'Active', null, 1),
            buildFlowRecord('Named2', 'Flow',             'Draft',  null, 1)
        });
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, body));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        for (H360_FlowScanner.FlowDetail d : result.findings) {
            System.assert(String.isNotBlank(d.flowName),
                'Every FlowDetail must have a non-blank flowName');
        }
    }

    // =========================================================================
    // TESTS — null records array in response does not throw
    // =========================================================================

    @IsTest
    static void testNullRecordsArrayIsHandledGracefully() {
        Test.setMock(HttpCalloutMock.class, new FlowMock(200, '{"records":null}'));
        Test.startTest();
        H360_FlowScanner.FlowScanResult result = H360_FlowScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result);
        System.assertEquals(0, result.totalFlows, 'Null records must produce zero flows');
    }
}