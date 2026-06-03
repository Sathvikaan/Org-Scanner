/**
 * ============================================================================
 * Class Name    : H360_IntegrationScanner
 * Purpose       : Scans integration-related metadata and Apex code to assess
 *                 Headless 360 integration readiness.
 *
 * What This Scanner Checks
 * -----------------------
 * 1. Named Credentials
 * 2. Connected Apps
 * 3. External Client Apps
 * 4. Apex classes using HTTP callouts
 * 5. Apex classes using Named Credentials (callout:)
 * 6. Apex classes using hardcoded URLs
 *
 * Scoring Model
 * -------------
 * Named Credential Adoption       = 50%
 * No Hardcoded URLs               = 20%
 * External Client Apps Adoption   = 30%
 *
 * Access Methods
 * --------------
 * - @AuraEnabled scan()       : Used by LWC
 * - @RestResource /scan       : Used by external APIs
 * - Batch Apex support        : Processes all Apex classes
 *
 * Best Practices
 * --------------
 * - No SOQL inside loops
 * - Bulk-safe
 * - Comment stripping to ignore commented code
 * - Exception handling
 * - No hard-coded endpoints
 * ============================================================================
 */
@RestResource(urlMapping='/h360/integration/scan/*')
global with sharing class H360_IntegrationScanner
implements Database.Batchable<SObject>, Database.Stateful {

    // =========================================================================
    // RESULT WRAPPER
    // =========================================================================
    public class IntegrationScanResult {
        @AuraEnabled public Integer totalNamedCredentials   = 0;
        @AuraEnabled public Integer totalConnectedApps      = 0;
        @AuraEnabled public Integer totalExternalClientApps = 0;

        @AuraEnabled public Integer totalApexHttpCalls      = 0;
        @AuraEnabled public Integer apexWithNamedCred       = 0;
        @AuraEnabled public Integer apexWithHardcoded       = 0;

        @AuraEnabled public Decimal score                   = 0;
        @AuraEnabled public String errorMessage;

        // Detailed class lists
        @AuraEnabled public List<String> apexHttpClassNames =
            new List<String>();

        @AuraEnabled public List<String> hardcodedClassNames =
            new List<String>();

        @AuraEnabled public List<String> namedCredentialClassNames =
            new List<String>();
    }

    // Stateful result used by Batch Apex
    private IntegrationScanResult stateResult =
        new IntegrationScanResult();

    // Stores latest batch result for retrieval
    private static IntegrationScanResult lastBatchResult;

    // =========================================================================
    // LWC ENTRY POINT
    // =========================================================================
    @AuraEnabled(cacheable=false)
    public static IntegrationScanResult scan() {
        try {
            // Metadata counts
            IntegrationScanResult result = new IntegrationScanResult();

            result.totalNamedCredentials =
                queryToolingCount(
                    'SELECT Id FROM NamedCredential'
                );

            result.totalConnectedApps =
                queryToolingCount(
                    'SELECT Id FROM ConnectedApplication'
                );

            try {
                result.totalExternalClientApps =
                    queryToolingCount(
                        'SELECT Id FROM ExternalClientApplication'
                    );
            } catch (Exception e) {
                // Object may not exist in older orgs
                result.totalExternalClientApps = 0;
            }

            // Scan Apex classes synchronously
            List<ApexClass> classes = [
                SELECT Name, Body
                FROM ApexClass
                WHERE NamespacePrefix = null
            ];

            for (ApexClass cls : classes) {
                processApexClass(result, cls.Name, cls.Body);
            }

            // Calculate score
            result.score = calculateScore(result);

            return result;

        } catch (Exception e) {
            IntegrationScanResult result =
                new IntegrationScanResult();
            result.errorMessage =
                'Integration scan failed: ' + e.getMessage();
            return result;
        }
    }

    // =========================================================================
    // OPTIONAL BATCH ENTRY POINT
    // Use when you want to scan very large orgs asynchronously.
    // =========================================================================
    @AuraEnabled
    public static Id startBatchScan() {
        H360_IntegrationScanner batch =
            new H360_IntegrationScanner();

        // Initialize metadata counts before batch starts
        batch.stateResult.totalNamedCredentials =
            queryToolingCount('SELECT Id FROM NamedCredential');

        batch.stateResult.totalConnectedApps =
            queryToolingCount('SELECT Id FROM ConnectedApplication');

        try {
            batch.stateResult.totalExternalClientApps =
                queryToolingCount(
                    'SELECT Id FROM ExternalClientApplication'
                );
        } catch (Exception e) {
            batch.stateResult.totalExternalClientApps = 0;
        }

        return Database.executeBatch(batch, 200);
    }

    // =========================================================================
    // BATCH START
    // =========================================================================
    global Database.QueryLocator start(
        Database.BatchableContext bc
    ) {
        return Database.getQueryLocator([
            SELECT Name, Body
            FROM ApexClass
            WHERE NamespacePrefix = null
        ]);
    }

    // =========================================================================
    // BATCH EXECUTE
    // =========================================================================
    global void execute(
        Database.BatchableContext bc,
        List<SObject> scope
    ) {
        for (SObject sob : scope) {
            ApexClass cls = (ApexClass) sob;
            processApexClass(
                stateResult,
                cls.Name,
                cls.Body
            );
        }
    }

    // =========================================================================
    // BATCH FINISH
    // =========================================================================
    global void finish(Database.BatchableContext bc) {
        stateResult.score =
            calculateScore(stateResult);

        lastBatchResult = stateResult;
    }

    // =========================================================================
    // GET LAST BATCH RESULT
    // =========================================================================
    @AuraEnabled(cacheable=false)
    public static IntegrationScanResult getLastBatchResult() {
        return lastBatchResult;
    }

    // =========================================================================
// REST API ENTRY POINT
// GET /services/apexrest/h360/integration/scan
//
// IMPORTANT:
// @RestResource methods declared as global cannot return an inner class type.
// Therefore, we serialize the IntegrationScanResult to JSON and return String.
// =========================================================================
@HttpGet
global static String doGet() {
    IntegrationScanResult result = scan();
    return JSON.serialize(result);
}

   // =========================================================================
// PROCESS ONE APEX CLASS
// =========================================================================
private static void processApexClass(
    IntegrationScanResult result,
    String className,
    String classBody
) {

    // =========================================================
    // EXCLUDE INTERNAL PROJECT CLASSES
    // =========================================================
    if (
        className != null &&
        (
            className == 'H360_ApexClassScanner'
            || className == 'H360_ApexClassScannerTest'
            || className == 'H360_FlowScanner'
            || className == 'H360_FlowScannerTest'
            || className == 'H360_IntegrationScanner'
            || className == 'H360_IntegrationScannerTest'
            || className == 'H360_MetadataScanner'
            || className == 'H360_MetadataScannerTest'
            || className == 'H360_RemediationEngine'
            || className == 'H360_RemediationEngineTest'
            || className == 'H360_ScanOrchestrator'
            || className == 'H360_ScanOrchestratorTest'
        )
    ) {
        return;
    }

    // Skip empty classes
    if (String.isBlank(classBody)) {
        return;
    }

    // =========================================================
    // REMOVE COMMENTS
    // =========================================================
    // Prevent commented URLs or commented HttpRequest
    // from affecting scan results.
    // =========================================================
    String body =
        stripComments(classBody).toLowerCase();

    // =========================================================
    // DETECT HTTP CALLOUT USAGE
    // =========================================================
    Boolean usesHttp =
        body.contains('httprequest') ||
        body.contains('httpresponse') ||
        body.contains('http.send') ||
        body.contains('new httprequest') ||
        body.contains('new http()');

    // Skip non-integration classes
    if (!usesHttp) {
        return;
    }

    // Count integration class
    result.totalApexHttpCalls++;

    result.apexHttpClassNames.add(className);

    // =========================================================
    // DETECT NAMED CREDENTIAL USAGE
    // =========================================================
    // Example:
    // callout:My_Named_Credential
    // =========================================================
    Boolean usesNamedCredential =
        body.contains('callout:');

    if (usesNamedCredential) {

        result.apexWithNamedCred++;

        result.namedCredentialClassNames
            .add(className);
    }

    // =========================================================
    // DETECT HARDCODED URL USAGE
    // =========================================================
    // IMPORTANT:
    // A single class may contain BOTH:
    // - Named Credential callouts
    // - Hardcoded URLs
    //
    // Therefore NEVER exclude hardcoded URLs
    // just because callout: exists.
    // =========================================================
    Boolean usesHardcoded =
        body.contains('https://') ||
        body.contains('http://');

    if (usesHardcoded) {

        result.apexWithHardcoded++;

        result.hardcodedClassNames
            .add(className);
    }
}

    // =========================================================================
// REMOVE COMMENTS FROM APEX SOURCE
// =========================================================================
// IMPORTANT:
// This method removes:
// - Block comments: /* */
// - Single-line comments starting with //
//
//
// BUT it preserves:
// - URLs like https://
// - URLs like http://
//
// Otherwise hardcoded URL detection fails.
// =========================================================================
private static String stripComments(String source) {

    if (String.isBlank(source)) {
        return '';
    }

    // ---------------------------------------------------------
    // Remove block comments
    // ---------------------------------------------------------
    String cleaned =
        source.replaceAll(
            '/\\*[\\s\\S]*?\\*/',
            ' '
        );

    // ---------------------------------------------------------
    // Remove single-line comments safely
    // Ignore URLs containing //
    // ---------------------------------------------------------
    List<String> lines =
        cleaned.split('\n');

    List<String> finalLines =
        new List<String>();

    for (String line : lines) {

        String trimmed = line.trim();

        // Preserve URLs
        if (
            trimmed.contains('http://') ||
            trimmed.contains('https://')
        ) {
            finalLines.add(line);
            continue;
        }

        Integer commentIndex =
            line.indexOf('//');

        if (commentIndex >= 0) {

            line =
                line.substring(
                    0,
                    commentIndex
                );
        }

        finalLines.add(line);
    }

    return String.join(
        finalLines,
        '\n'
    );
}

    // =========================================================================
    // TOOLING API COUNT HELPER
    // =========================================================================
    private static Integer queryToolingCount(
        String soql
    ) {
        try {
            String endpoint =
                URL.getOrgDomainUrl().toExternalForm()
                + '/services/data/v61.0/tooling/query/?q='
                + EncodingUtil.urlEncode(
                    soql,
                    'UTF-8'
                );

            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');
            req.setHeader(
                'Authorization',
                'Bearer ' + UserInfo.getSessionId()
            );
            req.setHeader(
                'Content-Type',
                'application/json'
            );
            req.setTimeout(120000);

            HttpResponse res =
                new Http().send(req);

            if (res.getStatusCode() != 200) {
                return 0;
            }

            Map<String, Object> body =
                (Map<String, Object>)
                JSON.deserializeUntyped(
                    res.getBody()
                );

            List<Object> records =
                (List<Object>) body.get('records');

            return records != null
                ? records.size()
                : 0;

        } catch (Exception e) {
            return 0;
        }
    }

    // =========================================================================
// SCORE CALCULATION
// =========================================================================
private static Decimal calculateScore(
    IntegrationScanResult r
) {
    // ---------------------------------------------------------------------
    // If the organization has no integration footprint at all,
    // there is nothing to remediate, so return a perfect score.
    // ---------------------------------------------------------------------
    Boolean noIntegrations =
        r.totalApexHttpCalls == 0 &&
        r.totalNamedCredentials == 0 &&
        r.totalConnectedApps == 0 &&
        r.totalExternalClientApps == 0;

    if (noIntegrations) {
        return 100;
    }

    Decimal score = 0;

    // -------------------------------------------------
    // 1. Named Credential Adoption (50%)
    // -------------------------------------------------
    if (r.totalApexHttpCalls > 0) {
        Decimal namedCredPct =
            ((Decimal) r.apexWithNamedCred
                / r.totalApexHttpCalls) * 100;

        score += namedCredPct * 0.50;
    } else {
        // No HTTP callouts = full points
        score += 50;
    }

    // -------------------------------------------------
    // 2. No Hardcoded URLs (20%)
    // -------------------------------------------------
    if (r.totalApexHttpCalls > 0) {
        Decimal noHardcodedPct =
            ((Decimal)
                (r.totalApexHttpCalls
                    - r.apexWithHardcoded)
                / r.totalApexHttpCalls) * 100;

        score += noHardcodedPct * 0.20;
    } else {
        // No HTTP callouts = full points
        score += 20;
    }

    // -------------------------------------------------
    // 3. External Client Apps Adoption (30%)
    // -------------------------------------------------
    Decimal totalApps =
        r.totalConnectedApps +
        r.totalExternalClientApps;

    if (totalApps > 0) {
        Decimal externalClientPct =
            ((Decimal) r.totalExternalClientApps
                / totalApps) * 100;

        score += externalClientPct * 0.30;
    } else {
        // No Connected Apps or External Client Apps = full points
        score += 30;
    }

    // -------------------------------------------------
    // Ensure score stays within valid range
    // -------------------------------------------------
    if (score < 0) {
        score = 0;
    }

    if (score > 100) {
        score = 100;
    }

    // Round to one decimal place
    return score.setScale(1);
}
}