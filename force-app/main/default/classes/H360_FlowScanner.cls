/**
 * ============================================================================
 * Class Name    : H360_FlowScanner
 * Purpose       : Scans Salesforce Flows and evaluates their readiness for
 *                 Headless 360 and Agentforce.
 *
 * This scanner checks:
 * 1. Whether the Flow is AutoLaunched (headless-ready)
 * 2. Whether the Flow is Active
 * 3. Whether the Flow has a Description
 * 4. Whether the Flow is not a Screen Flow
 * 5. Whether the Flow contains invocable actions
 *
 * Output:
 * - Aggregate metrics (counts)
 * - Flow-level findings
 * - Final readiness score (0-100)
 * - Error messages if scan fails
 *
 * Data Source:
 * - Salesforce Tooling API (Flow object)
 *
 * Best Practices:
 * - No SOQL inside loops
 * - Processes only the latest version of each Flow
 * - Uses wrapper classes for structured output
 * - Includes exception handling
 * ============================================================================
 */
public with sharing class H360_FlowScanner {

    // =====================================================
    // RESULT WRAPPER
    // =====================================================
    /**
     * Wrapper class that stores the overall scan result.
     * Returned to the LWC and orchestrator.
     */
    public class FlowScanResult {

        /** Total number of unique Flows scanned */
        @AuraEnabled public Integer totalFlows = 0;

        /** Number of AutoLaunched (headless-ready) Flows */
        @AuraEnabled public Integer headlessReadyFlows = 0;

        /** Number of Flows whose Status = Active */
        @AuraEnabled public Integer activeFlows = 0;

        /** Number of Flows with Description populated */
        @AuraEnabled public Integer withDescription = 0;

        /** Number of Flows that are NOT Screen Flows */
        @AuraEnabled public Integer nonScreenFlows = 0;

        /** Number of Flows that contain at least one invocable action */
        @AuraEnabled public Integer flowsWithInvocableActions = 0;

        /** Final readiness score (0–100) */
        @AuraEnabled public Decimal score = 0;

        /** Detailed results for every Flow */
        @AuraEnabled public List<FlowDetail> findings = new List<FlowDetail>();

        /** Error message if the scan fails */
        @AuraEnabled public String errorMessage;
    }

    // =====================================================
    // FLOW DETAIL
    // =====================================================
    /**
     * Stores detailed information about a single Flow.
     */
    public class FlowDetail {

        /** Flow label shown in Setup */
        @AuraEnabled public String flowName;

        /** Flow ProcessType (Flow, AutoLaunchedFlow, etc.) */
        @AuraEnabled public String flowType;

        /** True if the Flow is AutoLaunched */
        @AuraEnabled public Boolean isHeadlessReady = false;

        /** True if the Flow status is Active */
        @AuraEnabled public Boolean isActive = false;

        /** True if the Description field is populated */
        @AuraEnabled public Boolean hasDescription = false;

        /** True if the Flow is a Screen Flow */
        @AuraEnabled public Boolean isScreenFlow = false;

        /**
         * True if the Flow contains invocable actions such as:
         * - Apex Actions
         * - Subflows
         * - External Service Actions
         * - Prompt Template Actions
         * - Agent Actions
         */
        @AuraEnabled public Boolean hasInvocableAction = false;
    }

    // =====================================================
    // MAIN SCAN METHOD
    // =====================================================
    /**
     * Main entry point.
     *
     * Steps:
     * 1. Query all Flow versions via Tooling API.
     * 2. Sort by Flow name and VersionNumber DESC.
     * 3. Process only the latest version of each Flow.
     * 4. Evaluate all readiness criteria.
     * 5. Calculate final score.
     *
     * @return FlowScanResult containing all findings and score.
     */
    @AuraEnabled(cacheable=false)
    public static FlowScanResult scan() {

        // Initialize the result wrapper.
        FlowScanResult result = new FlowScanResult();

        // Get the base URL of the current Salesforce org.
        String baseUrl = URL.getOrgDomainUrl().toExternalForm();

        // Query all Flow versions ordered by newest first.
        // We later process only the first occurrence of each MasterLabel.
        String soql =
            'SELECT Id, MasterLabel, ProcessType, Status, Description, VersionNumber ' +
            'FROM Flow ' +
            'ORDER BY MasterLabel, VersionNumber DESC';

        // Build the Tooling API endpoint.
        String endpoint =
            baseUrl +
            '/services/data/v61.0/tooling/query/?q=' +
            EncodingUtil.urlEncode(soql, 'UTF-8');

        try {
            // Create HTTP request.
            HttpRequest req = new HttpRequest();
            req.setEndpoint(endpoint);
            req.setMethod('GET');

            // Authenticate using the current user's session ID.
            req.setHeader(
                'Authorization',
                'Bearer ' + UserInfo.getSessionId()
            );

            req.setHeader('Content-Type', 'application/json');
            req.setTimeout(120000);

            // Execute the Tooling API callout.
            HttpResponse res = new Http().send(req);

            // If the API call fails, capture the error and return.
            if (res.getStatusCode() != 200) {
                result.errorMessage =
                    'HTTP ' + res.getStatusCode() + ': ' + res.getBody();
                return result;
            }

            // Parse JSON response into Apex objects.
            Map<String, Object> body =
                (Map<String, Object>) JSON.deserializeUntyped(res.getBody());

            // Extract records array.
            List<Object> records =
                (List<Object>) body.get('records');

            // Track Flow names already processed.
            // Prevents counting multiple versions of the same Flow.
            Set<String> processedFlowNames = new Set<String>();

            if (records != null) {
                for (Object rec : records) {

                    // Convert each record to a generic map.
                    Map<String, Object> fm =
                        (Map<String, Object>) rec;

                    // Get Flow label.
                    String flowName =
                        (String) fm.get('MasterLabel');

                    // Skip records with blank names.
                    if (String.isBlank(flowName)) {
                        continue;
                    }

                    // Skip older versions.
                    if (processedFlowNames.contains(flowName)) {
                        continue;
                    }

                    // Mark this Flow as processed.
                    processedFlowNames.add(flowName);

                    // Process only the latest version.
                    processFlow(result, fm);
                }
            }

        } catch (Exception e) {
            // Capture any unexpected errors.
            result.errorMessage =
                'Flow scan failed: ' + e.getMessage();
        }

        // Calculate the final readiness score.
        result.score = calculateScore(result);

        // Debug the full result in logs.
        System.debug(
            'Flow Scan Result: ' +
            JSON.serializePretty(result)
        );

        return result;
    }

    // =====================================================
    // PROCESS EACH FLOW
    // =====================================================
    /**
     * Evaluates one Flow and updates aggregate counters.
     *
     * @param result Overall result wrapper.
     * @param fm     Tooling API record.
     */
    private static void processFlow(
        FlowScanResult result,
        Map<String, Object> fm
    ) {
        // Safety check.
        if (fm == null) {
            return;
        }

        // Count this unique Flow.
        result.totalFlows++;

        // Create detail object.
        FlowDetail d = new FlowDetail();

        // Flow label.
        d.flowName = (String) fm.get('MasterLabel');

        // Flow ProcessType.
        d.flowType = (String) fm.get('ProcessType');

        // Flow Status.
        String status = (String) fm.get('Status');

        // Check whether Description is populated.
        d.hasDescription =
            String.isNotBlank((String) fm.get('Description'));

        if (d.hasDescription) {
            result.withDescription++;
        }

        // Active if Status = Active.
        d.isActive =
            String.isNotBlank(status) &&
            status.trim().equalsIgnoreCase('Active');

        if (d.isActive) {
            result.activeFlows++;
        }

        // Normalize ProcessType for case-insensitive comparisons.
        String processType =
            String.isNotBlank(d.flowType)
            ? d.flowType.trim().toLowerCase()
            : '';

        // Screen Flow detection.
        // ProcessType = "Flow" indicates a Screen Flow.
        d.isScreenFlow =
            processType == 'flow';

        if (!d.isScreenFlow) {
            result.nonScreenFlows++;
        }

        // Headless-ready detection.
        // AutoLaunched Flows are suitable for Agentforce.
        d.isHeadlessReady =
            processType == 'autolaunchedflow' ||
            processType == 'autolaunched';

        if (d.isHeadlessReady) {
            result.headlessReadyFlows++;
        }

        // =====================================================
        // INVOCABLE ACTION CHECK
        // =====================================================
        // Current assumption:
        // The Flow does NOT contain invocable actions unless
        // explicitly detected.
        //
        // Future enhancement:
        // Parse Flow metadata XML to detect:
        // - Apex Actions
        // - Subflows
        // - External Service Actions
        // - Prompt Template Actions
        // - Agent Actions
        d.hasInvocableAction = false;

        // Increment count only if invocable actions are detected.
        if (d.hasInvocableAction) {
            result.flowsWithInvocableActions++;
        }

        // Store detailed finding.
        result.findings.add(d);
    }

    // =====================================================
    // SCORE CALCULATION
    // =====================================================
    /**
     * Calculates the final Flow readiness score.
     *
     * Scoring Weights:
     * - Headless Ready       = 20%
     * - Active               = 20%
     * - Description          = 20%
     * - Non-Screen Flow      = 20%
     * - Invocable Actions    = 20%
     *
     * @param r Aggregate scan result.
     * @return Decimal score between 0 and 100.
     */
    private static Decimal calculateScore(
        FlowScanResult r
    ) {
        // If no Flows exist, return a perfect score.
        if (r.totalFlows == 0) {
            return 100;
        }

        // Convert count to Decimal to avoid integer division.
        Decimal total = Decimal.valueOf(r.totalFlows);

        // Percentage of AutoLaunched Flows.
        Decimal headlessPct =
            (r.headlessReadyFlows / total) * 100;

        // Percentage of Active Flows.
        Decimal activePct =
            (r.activeFlows / total) * 100;

        // Percentage of Flows with Descriptions.
        Decimal descriptionPct =
            (r.withDescription / total) * 100;

        // Percentage of Flows that are not Screen Flows.
        Decimal nonScreenPct =
            (r.nonScreenFlows / total) * 100;

        // Percentage of Flows with invocable actions.
        Decimal invocableActionPct =
            (r.flowsWithInvocableActions / total) * 100;

        // Weighted score calculation.
        Decimal finalScore =
            (headlessPct * 0.20) +
            (activePct * 0.20) +
            (descriptionPct * 0.20) +
            (nonScreenPct * 0.20) +
            (invocableActionPct * 0.20);

        // Round to one decimal place.
        return finalScore.setScale(1);
    }
}