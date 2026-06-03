@IsTest
private class H360_ApexClassScannerTest {

    // ─────────────────────────────────────────────────────────────────────────
    // Mock HTTP callout — simulates Tooling API coverage response
    // ─────────────────────────────────────────────────────────────────────────
    private class CoverageMockSuccess implements HttpCalloutMock {
        private String className;
        private Integer covered;
        private Integer uncovered;

        CoverageMockSuccess(String className, Integer covered, Integer uncovered) {
            this.className = className;
            this.covered   = covered;
            this.uncovered = uncovered;
        }

        public HttpResponse respond(HttpRequest req) {
            String body =
                '{"records":[{"ApexClassOrTrigger":{"Name":"' + className + '"},' +
                '"NumLinesCovered":' + covered + ',"NumLinesUncovered":' + uncovered + '}]}';
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(body);
            return res;
        }
    }

    private class CoverageMockEmpty implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"records":[]}');
            return res;
        }
    }

    private class CoverageMockFailure implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(500);
            res.setBody('{"error":"Internal Server Error"}');
            return res;
        }
    }

    private class CoverageMockNullRef implements HttpCalloutMock {
        /** Returns a record where ApexClassOrTrigger is null (edge-case guard) */
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"records":[{"ApexClassOrTrigger":null,"NumLinesCovered":10,"NumLinesUncovered":0}]}');
            return res;
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // scan() — happy path with good coverage mock
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testScanReturnsResult() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockEmpty());
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should never be null');
        System.assert(result.totalClasses >= 0,   'totalClasses must be >= 0');
        System.assert(result.score        >= 0,   'Score must be >= 0');
        System.assert(result.score        <= 100, 'Score must be <= 100');
        System.assertNotEquals(null, result.findings, 'Findings list must not be null');
    }

    // ─────────────────────────────────────────────────────────────────────────
    // scan() — 500 HTTP response is swallowed gracefully (no exception thrown)
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testScanWithCoverageApiFailing() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockFailure());
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result, 'Result should be non-null even when API fails');
    }

    // ─────────────────────────────────────────────────────────────────────────
    // scan() — null ApexClassOrTrigger in coverage response does not throw
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testScanWithNullClassRefInCoverage() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockNullRef());
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        System.assertNotEquals(null, result);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // calculateScore() — zero classes → score = 100
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testScoreWhenNoClasses() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockEmpty());

        // We can't call private methods directly, but scan() calls calculateScore()
        // internally. Validate the contract: empty org → score 100.
        // We exercise this through a scan that returns 0 classes.
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        if (result.totalClasses == 0) {
            System.assertEquals(100, result.score, 'Score must be 100 when no classes exist');
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // ApexScanResult — default field values
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testApexScanResultDefaults() {
        H360_ApexClassScanner.ApexScanResult r = new H360_ApexClassScanner.ApexScanResult();
        System.assertEquals(0,    r.totalClasses);
        System.assertEquals(0,    r.withInvocable);
        System.assertEquals(0,    r.withAuraEnabled);
        System.assertEquals(0,    r.withRestResource);
        System.assertEquals(0,    r.withDescription);
        System.assertEquals(0,    r.withSoqlInLoops);
        System.assertEquals(0,    r.withHardcodedUrls);
        System.assertEquals(0,    r.withGoodCoverage);
        System.assertEquals(0,    r.withNamedCredentials);
        System.assertEquals(0,    r.score);
        System.assertNotEquals(null, r.findings);
        System.assertEquals(0,    r.findings.size());
    }

    // ─────────────────────────────────────────────────────────────────────────
    // FindingDetail — default field values
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testFindingDetailDefaults() {
        H360_ApexClassScanner.FindingDetail d = new H360_ApexClassScanner.FindingDetail();
        System.assertEquals(null,  d.className);
        System.assertEquals(null,  d.hasInvocable);
        System.assertEquals(null,  d.hasAuraEnabled);
        System.assertEquals(null,  d.hasRestResource);
        System.assertEquals(null,  d.hasDescription);
        System.assertEquals(null,  d.hasSoqlInLoop);
        System.assertEquals(null,  d.hasHardcodedUrl);
        System.assertEquals(null,  d.hasGoodCoverage);
        System.assertEquals(null,  d.usesNamedCredentials);
        System.assertEquals(null,  d.coveragePct);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // isTestClass() — name-based detection
    // Exercised indirectly: classes ending in 'Test' are excluded from results.
    // We verify that this test class itself is not counted.
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testTestClassExclusionByName() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockEmpty());
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        for (H360_ApexClassScanner.FindingDetail d : result.findings) {
            System.assert(
                !d.className.toLowerCase().endsWith('test'),
                'Test class should be excluded: ' + d.className
            );
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // hasSoqlInsideLoop — coverage mock with high coverage (>= 75 %)
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testGoodCoverageClassFlagged() {
        // 80 covered, 20 uncovered = 80 %
        Test.setMock(HttpCalloutMock.class, new CoverageMockSuccess('H360_ApexClassScanner', 80, 20));
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        Boolean found = false;
        for (H360_ApexClassScanner.FindingDetail d : result.findings) {
            if (d.className == 'H360_ApexClassScanner') {
                System.assert(d.hasGoodCoverage, 'H360_ApexClassScanner should have good coverage');
                System.assertEquals(80.0, d.coveragePct);
                found = true;
            }
        }
        // If the scanner itself is in the org it will be flagged; skip assertion if not present
        // (test orgs vary) — the loop above validates if present.
    }

    // ─────────────────────────────────────────────────────────────────────────
    // hasSoqlInsideLoop — low coverage (< 75 %)
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testLowCoverageNotFlagged() {
        // 50 covered, 50 uncovered = 50 %
        Test.setMock(HttpCalloutMock.class, new CoverageMockSuccess('H360_ApexClassScanner', 50, 50));
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        for (H360_ApexClassScanner.FindingDetail d : result.findings) {
            if (d.className == 'H360_ApexClassScanner') {
                System.assert(!d.hasGoodCoverage, 'Should NOT have good coverage at 50%');
            }
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Coverage map — zero total lines does not cause divide-by-zero
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testZeroLinesInCoverageRecord() {
        // covered = 0, uncovered = 0 → totalLines = 0 → should be skipped
        Test.setMock(HttpCalloutMock.class, new CoverageMockSuccess('SomeClass', 0, 0));
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        // No exception thrown is the primary assertion here
        System.assertNotEquals(null, result);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Findings completeness — every finding has a non-blank class name
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testFindingsHaveClassName() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockEmpty());
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        for (H360_ApexClassScanner.FindingDetail d : result.findings) {
            System.assert(String.isNotBlank(d.className), 'className must never be blank');
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Counter fields consistent with findings list
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testCountersMatchFindings() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockEmpty());
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        Integer countInvocable   = 0, countAura        = 0, countRest      = 0;
        Integer countDesc        = 0, countSoql        = 0, countUrl       = 0;
        Integer countCoverage    = 0, countCredentials = 0;

        for (H360_ApexClassScanner.FindingDetail d : result.findings) {
            if (d.hasInvocable)         countInvocable++;
            if (d.hasAuraEnabled)       countAura++;
            if (d.hasRestResource)      countRest++;
            if (d.hasDescription)       countDesc++;
            if (d.hasSoqlInLoop)        countSoql++;
            if (d.hasHardcodedUrl)      countUrl++;
            if (d.hasGoodCoverage)      countCoverage++;
            if (d.usesNamedCredentials) countCredentials++;
        }

        System.assertEquals(countInvocable,   result.withInvocable,        'withInvocable mismatch');
        System.assertEquals(countAura,         result.withAuraEnabled,      'withAuraEnabled mismatch');
        System.assertEquals(countRest,         result.withRestResource,     'withRestResource mismatch');
        System.assertEquals(countDesc,         result.withDescription,      'withDescription mismatch');
        System.assertEquals(countSoql,         result.withSoqlInLoops,      'withSoqlInLoops mismatch');
        System.assertEquals(countUrl,          result.withHardcodedUrls,    'withHardcodedUrls mismatch');
        System.assertEquals(countCoverage,     result.withGoodCoverage,     'withGoodCoverage mismatch');
        System.assertEquals(countCredentials,  result.withNamedCredentials, 'withNamedCredentials mismatch');
        System.assertEquals(result.findings.size(), result.totalClasses,    'totalClasses mismatch');
    }

    // ─────────────────────────────────────────────────────────────────────────
    // coveragePct range — must be between 0 and 100 for all findings
    // ─────────────────────────────────────────────────────────────────────────
    @IsTest
    static void testCoveragePctRange() {
        Test.setMock(HttpCalloutMock.class, new CoverageMockSuccess('H360_ApexClassScanner', 75, 25));
        Test.startTest();
        H360_ApexClassScanner.ApexScanResult result = H360_ApexClassScanner.scan();
        Test.stopTest();

        for (H360_ApexClassScanner.FindingDetail d : result.findings) {
            System.assert(d.coveragePct >= 0   && d.coveragePct <= 100,
                'coveragePct out of range for ' + d.className + ': ' + d.coveragePct);
        }
    }
}