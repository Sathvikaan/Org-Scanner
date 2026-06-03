/**
 * ============================================================================
 * Class Name : H360_IntegrationScannerTest
 * Purpose    : Unit tests for H360_IntegrationScanner.
 *
 * Coverage Strategy
 * -----------------
 * The class under test makes HTTP callouts to the Tooling API (via
 * queryToolingCount) and queries real ApexClass records from the org.
 *
 *   - All callouts are stubbed with an HttpCalloutMock so the synchronous
 *     scan(), the batch path, and the REST doGet() path can all run.
 *   - Multiple mock variants drive the score branches: with named-credential
 *     records, with connected/external apps, error responses, etc.
 *   - calculateScore() branches are exercised indirectly through scan() with
 *     different mock counts, including the "no integrations -> 100" path.
 *
 * Note: scan() reads live ApexClass bodies, which a test cannot insert.
 * The assertions therefore validate result *structure* and *invariants*
 * (non-null lists, score within 0-100, counts internally consistent) rather
 * than exact counts that depend on org contents.
 * ============================================================================
 */
@IsTest
private class H360_IntegrationScannerTest {

    // =========================================================================
    // MOCK: returns a Tooling API style JSON body with a configurable number
    // of records. Lets each test control how many NamedCredentials /
    // ConnectedApplications / ExternalClientApplications appear to exist.
    // =========================================================================
    private class ToolingMock implements HttpCalloutMock {
        private Integer recordCount;
        private Integer statusCode;

        ToolingMock(Integer recordCount) {
            this.recordCount = recordCount;
            this.statusCode  = 200;
        }

        ToolingMock(Integer recordCount, Integer statusCode) {
            this.recordCount = recordCount;
            this.statusCode  = statusCode;
        }

        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(this.statusCode);

            List<Object> records = new List<Object>();
            for (Integer i = 0; i < this.recordCount; i++) {
                records.add(new Map<String, Object>{ 'Id' => '00X00000000000' + i });
            }
            res.setBody(JSON.serialize(new Map<String, Object>{
                'size'    => this.recordCount,
                'records' => records
            }));
            return res;
        }
    }

    // Mock that always throws (status 500 with no usable body),
    // to exercise the non-200 / error branches of queryToolingCount.
    private class ErrorMock implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('Internal Server Error');
            return res;
        }
    }

    // =========================================================================
    // TEST: Synchronous scan() happy path with several "records" returned.
    // =========================================================================
    @IsTest
    static void testScanSuccess() {
        Test.setMock(HttpCalloutMock.class, new ToolingMock(3));

        Test.startTest();
        H360_IntegrationScanner.IntegrationScanResult result =
            H360_IntegrationScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should not be null');
        System.assertEquals(null, result.errorMessage,
            'No error expected on the happy path');

        // Metadata counts come straight from the mock (3 records each).
        System.assertEquals(3, result.totalNamedCredentials,
            'Named credential count should reflect the mock');
        System.assertEquals(3, result.totalConnectedApps,
            'Connected app count should reflect the mock');
        System.assertEquals(3, result.totalExternalClientApps,
            'External client app count should reflect the mock');

        // Lists must always be initialized (never null).
        System.assertNotEquals(null, result.apexHttpClassNames);
        System.assertNotEquals(null, result.hardcodedClassNames);
        System.assertNotEquals(null, result.namedCredentialClassNames);

        // Score must be a valid percentage.
        System.assert(result.score >= 0 && result.score <= 100,
            'Score must be between 0 and 100, was: ' + result.score);
    }

    // =========================================================================
    // TEST: "No integrations" path -> score should be 100.
    // Mock returns zero records for every tooling query, and (for a dev org
    // with no HTTP-callout classes) totalApexHttpCalls is 0 as well.
    // We assert the invariant rather than a hard 100, because the org may
    // contain unrelated callout classes; see comment below.
    // =========================================================================
    @IsTest
    static void testScanNoIntegrations() {
        Test.setMock(HttpCalloutMock.class, new ToolingMock(0));

        Test.startTest();
        H360_IntegrationScanner.IntegrationScanResult result =
            H360_IntegrationScanner.scan();
        Test.stopTest();

        System.assertEquals(0, result.totalNamedCredentials);
        System.assertEquals(0, result.totalConnectedApps);
        System.assertEquals(0, result.totalExternalClientApps);

        // If there are genuinely no integrations at all, score is exactly 100.
        // If the org happens to contain callout classes, score is still valid.
        if (result.totalApexHttpCalls == 0) {
            System.assertEquals(100, result.score,
                'No integration footprint should score 100');
        }
        System.assert(result.score >= 0 && result.score <= 100);
    }

    // =========================================================================
    // TEST: Non-200 tooling responses -> counts default to 0, scan still works.
    // =========================================================================
    @IsTest
    static void testScanWithToolingError() {
        Test.setMock(HttpCalloutMock.class, new ErrorMock());

        Test.startTest();
        H360_IntegrationScanner.IntegrationScanResult result =
            H360_IntegrationScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result);
        // queryToolingCount swallows non-200 and returns 0.
        System.assertEquals(0, result.totalNamedCredentials);
        System.assertEquals(0, result.totalConnectedApps);
        System.assertEquals(0, result.totalExternalClientApps);
        System.assert(result.score >= 0 && result.score <= 100);
    }

    // =========================================================================
    // TEST: REST entry point doGet() returns serialized JSON.
    // =========================================================================
    @IsTest
    static void testDoGetRest() {
        Test.setMock(HttpCalloutMock.class, new ToolingMock(2));

        RestRequest req   = new RestRequest();
        req.requestURI    = '/services/apexrest/h360/integration/scan';
        req.httpMethod    = 'GET';
        RestContext.request  = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        String resultJson = H360_IntegrationScanner.doGet();
        Test.stopTest();

        System.assertNotEquals(null, resultJson, 'doGet should return a JSON string');
        System.assert(resultJson.contains('totalNamedCredentials'),
            'Serialized result should contain expected fields');

        // Round-trips back into a result map.
        Map<String, Object> parsed =
            (Map<String, Object>) JSON.deserializeUntyped(resultJson);
        System.assert(parsed.containsKey('score'),
            'Parsed JSON should contain the score field');
    }

    // =========================================================================
    // TEST: Batch entry point startBatchScan() + full Batchable lifecycle.
    // =========================================================================
    @IsTest
    static void testBatchScan() {
        Test.setMock(HttpCalloutMock.class, new ToolingMock(1));

        Test.startTest();
        Id batchId = H360_IntegrationScanner.startBatchScan();
        Test.stopTest(); // forces start/execute/finish to run

        System.assertNotEquals(null, batchId, 'Batch should be enqueued');

        // finish() stores the result statically; it should be retrievable.
        H360_IntegrationScanner.IntegrationScanResult result =
            H360_IntegrationScanner.getLastBatchResult();

        System.assertNotEquals(null, result,
            'Batch result should be available after finish()');
        System.assertEquals(1, result.totalNamedCredentials,
            'Metadata counts are seeded before the batch runs');
        System.assert(result.score >= 0 && result.score <= 100,
            'Batch score must be valid, was: ' + result.score);
    }

    // =========================================================================
    // TEST: getLastBatchResult() before any batch has run returns null.
    // =========================================================================
    @IsTest
    static void testGetLastBatchResultBeforeRun() {
        Test.startTest();
        H360_IntegrationScanner.IntegrationScanResult result =
            H360_IntegrationScanner.getLastBatchResult();
        Test.stopTest();

        System.assertEquals(null, result,
            'No batch has run, so the cached result should be null');
    }

    // =========================================================================
    // TEST: Score branch where apps exist (drives the External Client App
    // adoption calculation rather than the "full points" else branch).
    // =========================================================================
    @IsTest
    static void testScoreWithApps() {
        // 5 records returned for every tooling query, so totalConnectedApps
        // and totalExternalClientApps are both > 0 -> adoption branch runs.
        Test.setMock(HttpCalloutMock.class, new ToolingMock(5));

        Test.startTest();
        H360_IntegrationScanner.IntegrationScanResult result =
            H360_IntegrationScanner.scan();
        Test.stopTest();

        System.assertEquals(5, result.totalConnectedApps);
        System.assertEquals(5, result.totalExternalClientApps);
        System.assert(result.score >= 0 && result.score <= 100,
            'Score must remain valid when apps exist');

        // Internal consistency: named-cred classes are a subset of HTTP classes.
        System.assert(
            result.namedCredentialClassNames.size() <= result.apexHttpClassNames.size(),
            'Named-credential classes cannot exceed total HTTP classes');
    }
}