/**
 * @class       H360_ScanOrchestrator
 * @description Central orchestrator for the Headless 360 Org Readiness Scanner.
 *              Coordinates all individual category scanners (Apex, Flow, Metadata,
 *              Integration), aggregates their scores into an overall readiness score,
 *              persists results to {@link Scan_Result__c}, and exposes
 *              {@code @AuraEnabled} methods for the LWC frontend to consume.
 *
 *              Execution flow:
 *              1. {@link #startScan} — creates a {@link Scan_Result__c} record
 *                 and fires an async future method.
 *              2. {@link #runScanAsync} — runs all scanners, computes scores,
 *                 saves findings, and updates the parent record to 'Completed'.
 *              3. LWC polls {@link #getScanStatus} every 5 seconds until
 *                 {@code Status__c} is 'Completed' or 'Failed'.
 *              4. LWC calls {@link #getFindings} to load the findings datatable.
 *
 * @author      Sathvika
 * @version     1.0
 * @date        2025-01-01
 */
public with sharing class H360_ScanOrchestrator {

    /**
     * @description Creates a new {@link Scan_Result__c} record in 'Pending' status
     *              and immediately fires {@link #runScanAsync} to begin the scan
     *              in an asynchronous future context (required for callout support).
     *
     *              Called directly by the LWC component on button click.
     *
     * @return  The {@code Id} of the newly created {@link Scan_Result__c} record.
     *          The LWC uses this Id to poll for status updates.
     */
    @AuraEnabled
    public static Id startScan() {
        Organization org = [SELECT Name FROM Organization LIMIT 1];
        Scan_Result__c sr = new Scan_Result__c();
        sr.Name        = 'H360 Scan - ' + Datetime.now().format('yyyy-MM-dd HH:mm');
        sr.Status__c   = 'Pending';
        sr.Scan_Date__c= Datetime.now();
        sr.Org_Name__c = org.Name;
        insert sr;
        runScanAsync(sr.Id);
        return sr.Id;
    }

    /**
     * @description Asynchronous future method that executes all four category
     *              scanners in sequence, computes the weighted overall score,
     *              updates the {@link Scan_Result__c} record, and delegates
     *              finding generation to {@link H360_RemediationEngine}.
     *
     *              Declared with {@code callout=true} because
     *              {@link H360_MetadataScanner} uses the Tooling API via HTTP callout.
     *
     *              Score weighting (each category contributes equally):
     *              - Apex score        : 25%
     *              - Flow score        : 25%
     *              - Metadata score    : 25%
     *              - Integration score : 25%
     *
     *              On any unhandled exception the {@link Scan_Result__c} status is
     *              set to 'Failed' and the error message and stack trace are written
     *              to {@code Scan_Notes__c} for debugging.
     *
     * @param  scanResultId  Id of the {@link Scan_Result__c} created by
     *                       {@link #startScan}.
     */
    @future(callout=true)
    public static void runScanAsync(Id scanResultId) {
        try {
            H360_ApexClassScanner.ApexScanResult        apex  = H360_ApexClassScanner.scan();
            H360_FlowScanner.FlowScanResult             flow  = H360_FlowScanner.scan();
            H360_MetadataScanner.MetadataScanResult     meta  = H360_MetadataScanner.scan();
            H360_IntegrationScanner.IntegrationScanResult integ = H360_IntegrationScanner.scan();

            Decimal overall = (
                apex.score  * 0.25 +
                flow.score  * 0.25 +
                meta.score  * 0.25 +
                integ.score * 0.25
            ).setScale(1);

            Scan_Result__c sr         = new Scan_Result__c(Id = scanResultId);
            sr.Apex_Score__c          = apex.score;
            sr.Flow_Score__c          = flow.score;
            sr.Metadata_Score__c      = meta.score;
            sr.Integration_Score__c   = integ.score;
            sr.Overall_Score__c       = overall;
            sr.Total_Classes_Scanned__c = apex.totalClasses;
            sr.Status__c              = 'Completed';
            update sr;

            H360_RemediationEngine.generateFindings(scanResultId, apex, flow, meta, integ);

            List<Scan_Finding__c> allFindings = [
                SELECT Id, Phase__c, Effort_Hours__c
                FROM Scan_Finding__c
                WHERE Scan_Result__c = :scanResultId
            ];

            Map<String, Decimal> hours = H360_RemediationEngine.calcPhaseHours(allFindings);

            Scan_Result__c sr2  = new Scan_Result__c(Id = scanResultId);
            sr2.Scan_Notes__c   = buildScanSummary(apex, flow, meta, integ, hours);
            update sr2;

        } catch (Exception e) {
            Scan_Result__c sr = new Scan_Result__c(Id = scanResultId);
            sr.Status__c      = 'Failed';
            sr.Scan_Notes__c  = 'Error: ' + e.getMessage() + '\n' + e.getStackTraceString();
            update sr;
        }
    }

    /**
     * @description Builds a JSON-serialized summary string of key scan metrics
     *              across all four categories and phase effort estimates.
     *              Stored in {@code Scan_Notes__c} on the {@link Scan_Result__c}
     *              record for downstream reporting or debugging.
     *
     * @param  apex   Completed result from {@link H360_ApexClassScanner}.
     * @param  flow   Completed result from {@link H360_FlowScanner}.
     * @param  meta   Completed result from {@link H360_MetadataScanner}.
     * @param  integ  Completed result from {@link H360_IntegrationScanner}.
     * @param  hours  Map of phase keys ('p1', 'p2', 'p3') to total effort hours,
     *                produced by {@link H360_RemediationEngine#calcPhaseHours}.
     * @return        A JSON string containing all summary key-value pairs.
     */
    private static String buildScanSummary(
        H360_ApexClassScanner.ApexScanResult apex,
        H360_FlowScanner.FlowScanResult flow,
        H360_MetadataScanner.MetadataScanResult meta,
        H360_IntegrationScanner.IntegrationScanResult integ,
        Map<String, Decimal> hours
    ) {
        return JSON.serialize(new Map<String, Object>{
            'apexTotal'       => apex.totalClasses,
            'apexInvocable'   => apex.withInvocable,
            'apexSoqlLoops'   => apex.withSoqlInLoops,
            'apexHardcoded'   => apex.withHardcodedUrls,
            'apexCoverage'    => apex.withGoodCoverage,
            'flowTotal'       => flow.totalFlows,
            'flowInvocable'   => flow.headlessReadyFlows,
            'flowActive'      => flow.activeFlows,
            'metaObjects'     => meta.totalObjects,
            'metaFields'      => meta.totalFields,
            'metaWithDesc'    => meta.fieldsWithDesc,
            'integNamedCreds' => integ.totalNamedCredentials,
            'integHardcoded'  => integ.apexWithHardcoded,
            'phase1Hours'     => hours.get('p1'),
            'phase2Hours'     => hours.get('p2'),
            'phase3Hours'     => hours.get('p3')
        });
    }

    /**
     * @description Returns the current state of a {@link Scan_Result__c} record
     *              including all category scores and summary statistics.
     *              Polled by the LWC every 5 seconds while {@code Status__c}
     *              is 'Pending' or 'In Progress'.
     *
     *              Declared {@code cacheable=false} to ensure every poll
     *              returns a fresh value from the server.
     *
     * @param  scanResultId  Id of the {@link Scan_Result__c} to retrieve.
     * @return               The {@link Scan_Result__c} record with all score
     *                       and summary fields populated.
     */
    @AuraEnabled(cacheable=false)
    public static Scan_Result__c getScanStatus(Id scanResultId) {
        return [
            SELECT Id, Name, Status__c, Overall_Score__c,
                   Apex_Score__c, Flow_Score__c, Metadata_Score__c,
                   Permission_Score__c, Integration_Score__c,
                   Total_Classes_Scanned__c, Total_Findings__c,
                   Total_Effort_Hours__c, High_Priority_Findings__c,
                   Org_Name__c, Scan_Date__c, Scan_Notes__c
            FROM Scan_Result__c
            WHERE Id = :scanResultId
            LIMIT 1
        ];
    }

    /**
     * @description Returns all {@link Scan_Finding__c} records for a completed
     *              scan, optionally filtered by category.
     *              Results are ordered by Priority ascending then Effort ascending
     *              so the highest-impact, lowest-effort items appear first.
     *
     *              Declared {@code cacheable=false} because findings are written
     *              asynchronously and must always be read fresh.
     *
     * @param  scanResultId  Id of the parent {@link Scan_Result__c}.
     * @param  category      Category filter value (e.g. 'Apex', 'Flow',
     *                       'Metadata', 'Integration'). Pass blank or 'All'
     *                       to return findings across all categories.
     * @return               Up to 500 {@link Scan_Finding__c} records matching
     *                       the filter, ordered by Priority then Effort.
     */
    @AuraEnabled(cacheable=false)
    public static List<Scan_Finding__c> getFindings(Id scanResultId, String category) {
        String q = 'SELECT Id, Name, Category__c, Class_Name__c, Finding_Type__c, '
            + 'Current_State__c, Remediation_Action__c, Effort_Hours__c, '
            + 'Priority__c, Phase__c, Finding_Status__c '
            + 'FROM Scan_Finding__c WHERE Scan_Result__c = :scanResultId';
        if (String.isNotBlank(category) && category != 'All') {
            q += ' AND Category__c = :category';
        }
        q += ' ORDER BY Priority__c ASC, Effort_Hours__c ASC LIMIT 500';
        return Database.query(q);
    }

    /**
     * @description Returns the most recently created {@link Scan_Result__c}
     *              record across the org, regardless of status.
     *              Used by the LWC on component load to restore the last
     *              scan result without requiring the user to re-run the scan.
     *
     *              Declared {@code cacheable=false} to always reflect the
     *              latest persisted record.
     *
     * @return  The most recent {@link Scan_Result__c} ordered by
     *          {@code Scan_Date__c} descending, or {@code null} if none exist.
     */
    @AuraEnabled(cacheable=false)
    public static Scan_Result__c getLatestScan() {
        List<Scan_Result__c> scans = [
            SELECT Id, Name, Status__c, Overall_Score__c,
                   Apex_Score__c, Flow_Score__c, Metadata_Score__c,
                   Permission_Score__c, Integration_Score__c,
                   Total_Classes_Scanned__c, Total_Findings__c,
                   Total_Effort_Hours__c, High_Priority_Findings__c,
                   Org_Name__c, Scan_Date__c, Scan_Notes__c
            FROM Scan_Result__c
            ORDER BY Scan_Date__c DESC
            LIMIT 1
        ];
        return scans.isEmpty() ? null : scans[0];
    }
}