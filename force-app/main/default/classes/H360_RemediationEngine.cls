public with sharing class H360_RemediationEngine {

    public static void generateFindings(
        Id scanResultId,
        H360_ApexClassScanner.ApexScanResult   apexResult,
        H360_FlowScanner.FlowScanResult        flowResult,
        H360_MetadataScanner.MetadataScanResult metaResult,
        //H360_PermissionScanner.PermissionScanResult permResult,
        H360_IntegrationScanner.IntegrationScanResult integResult
    ) {
        List<Scan_Finding__c> findings = new List<Scan_Finding__c>();
        Integer counter = 1;

        // ── APEX ──────────────────────────────────────────────────────
        for (H360_ApexClassScanner.FindingDetail fd : apexResult.findings) {

            if (!fd.hasInvocable && !fd.hasAuraEnabled && !fd.hasRestResource) {
                findings.add(makeFinding(scanResultId, counter++,
                    'Apex', fd.className, 'No Agent Entry Point',
                    'No @InvocableMethod, @AuraEnabled, or @RestResource annotation found.',
                    'Add @InvocableMethod with typed InvocableVariable parameters so agents can discover and call this class.',
                    1.0, 'Medium', 'Quick Win'));
            }
            if (fd.hasSoqlInLoop) {
                findings.add(makeFinding(scanResultId, counter++,
                    'Apex', fd.className, 'SOQL Inside Loop',
                    'SOQL query detected inside a for/while loop — governor limit risk.',
                    'Collect all IDs first, run one bulk SOQL outside the loop, then use a Map to look up results.',
                    2.0, 'High', 'Refactor'));
            }
            if (!fd.hasDescription) {
                findings.add(makeFinding(scanResultId, counter++,
                    'Apex', fd.className, 'Missing Documentation',
                    'No Javadoc /** */ comment block found on class.',
                    'Add a Javadoc comment describing purpose, inputs, outputs, and agent use cases.',
                    0.25, 'Low', 'Quick Win'));
            }
            if (fd.hasHardcodedUrl) {
                findings.add(makeFinding(scanResultId, counter++,
                    'Apex', fd.className, 'Hardcoded Endpoint URL',
                    'HTTP/HTTPS URL hardcoded in class body instead of using Named Credential.',
                    'Create a Named Credential for the target service and replace the URL with callout:NamedCredentialName.',
                    2.0, 'High', 'Refactor'));
            }
            if (!fd.hasGoodCoverage) {
                findings.add(makeFinding(scanResultId, counter++,
                    'Apex', fd.className, 'Insufficient Test Coverage',
                    'Test coverage is ' + fd.coveragePct + '% — below the 75% minimum.',
                    'Write @IsTest methods covering main paths, error paths, and bulk scenarios (200+ records).',
                    4.0, 'High', 'Refactor'));
            }
        }
// ── FLOW ──────────────────────────────────────────────────────

// Create a summary finding whenever Flow score is below 100.
if (flowResult.score < 100) {

    Integer missingDescriptions    = 0;
    Integer nonHeadlessReadyFlows  = 0;
    Integer inactiveFlows          = 0;
    Integer screenFlows            = 0;
    Integer autoLaunchedFlows      = 0;
    Integer noInvocableActionFlows = 0;

    // Recalculate all metrics directly from the findings list
    for (H360_FlowScanner.FlowDetail fd : flowResult.findings) {

        // Does the Flow have a Description?
        if (!fd.hasDescription) {
            missingDescriptions++;
        }

        // Is the Flow headless-ready (AutoLaunched)?
        if (!fd.isHeadlessReady) {
            nonHeadlessReadyFlows++;
        }

        // Count AutoLaunched Flows
        if (fd.isHeadlessReady) {
            autoLaunchedFlows++;
        }

        // Is the Flow Active?
        if (!fd.isActive) {
            inactiveFlows++;
        }

        // Is it a Screen Flow?
        if (fd.isScreenFlow) {
            screenFlows++;
        }

        // Does the Flow contain any invocable actions?
        if (!fd.hasInvocableAction) {
            noInvocableActionFlows++;
        }
    }

    // Total unique flows scanned
    Integer totalFlows = flowResult.totalFlows;

    // Build a clear business-friendly explanation
    String currentState =
        'Flow readiness score is ' + flowResult.score + '%. '
        + 'Out of ' + totalFlows + ' flow(s): '
        + screenFlows + ' are Screen Flows, '
        + autoLaunchedFlows + ' are AutoLaunched Flows, '
        + inactiveFlows + ' are inactive, '
        + missingDescriptions + ' are missing descriptions, '
        + nonHeadlessReadyFlows + ' are not headless-ready (cannot be invoked by agents), '
        + 'and '
        + noInvocableActionFlows + ' do not contain invocable actions '
        + '(such as Apex Actions, Subflows, or External Service Actions).';

    // Remediation guidance
    String remediation =
        'To reach 100%: '
        + 'convert Screen Flows to AutoLaunched Flows where appropriate, '
        + 'activate all required flows, '
        + 'add descriptions to every flow, '
        + 'and add invocable actions such as Apex Actions, Subflows, '
        + 'or External Service Actions where needed.';

    // Create the finding record
    findings.add(makeFinding(
        scanResultId,
        counter++,
        'Flow',
        'All Flows',
        'Flow Readiness Below 100%',
        currentState,
        remediation,
        1.0,
        flowResult.score < 50 ? 'High' :
        flowResult.score < 80 ? 'Medium' :
                                'Low',
        'Quick Win'
    ));
}
        // ── METADATA ──────────────────────────────────────────────────
        for (H360_MetadataScanner.ObjectDetail od : metaResult.objectDetails) {
    if (od.totalFields > 0 && od.fieldsWithDesc < od.totalFields) {
        Integer missing = od.totalFields - od.fieldsWithDesc;

        findings.add(makeFinding(
            scanResultId,
            counter++,
            'Metadata',
            od.objectName,
            'Poor Field Description Coverage',
            od.fieldsWithDesc + '/' + od.totalFields +
                ' fields have descriptions (' + od.descCoverage + '%).',
            'Go to Setup → Object Manager → ' + od.objectLabel +
                ' → Fields → add descriptions to all ' + missing +
                ' fields missing them.',
            (missing * 2.0) / 60.0,
            od.descCoverage < 20 ? 'High' : 'Medium',
            'Quick Win'
        ));
    }
}

        // ── PERMISSION ────────────────────────────────────────────────
       // if (!permResult.hasAgentProfile) {
         //   findings.add(makeFinding(scanResultId, counter++,
         ////       'Permission', 'Permission Model', 'No Agent Profile Detected',
         ////       'No profile or permission set named with agent/api/integration keywords found.',
         ////       'Create a "Headless Agent" Permission Set with least-privilege access. Assign API Only license. Enable IP restrictions.',
         ////       8.0, 'High', 'Architecture'));
        //}
        //if (!permResult.hasFLSConfigured) {
        //    findings.add(makeFinding(scanResultId, counter++,
        //        'Permission', 'Field-Level Security', 'FLS Not Configured for Agent User',
        //        'No permission set with explicit FLS grants found for agent operations.',
        //        'Create a Permission Set granting Read/Edit access only to fields agents need. Deny sensitive fields (SSN, financial data).',
        //        16.0, 'High', 'Architecture'));
        //}

        // ── INTEGRATION ───────────────────────────────────────────────
        // ── INTEGRATION ───────────────────────────────────────────────

// Create a summary finding whenever Integration score is less than 100.
// This guarantees that if the UI shows 75, 80, 90, etc.,
// at least one finding will appear.
// ── INTEGRATION ─────────────────────────────────────────

// Create a summary finding whenever Integration score < 100
if (integResult.score < 100) {

    String currentState =
        'Integration readiness score is ' + integResult.score + '%. '
        + integResult.apexWithHardcoded + ' Apex class(es) use hardcoded URLs, '
        + integResult.totalConnectedApps + ' Connected App(s) exist, and '
        + integResult.totalExternalClientApps + ' External Client App(s) are configured. '
        + integResult.apexWithNamedCred + ' Apex class(es) use Named Credentials.';

    String remediation =
        'To reach 100%, replace hardcoded URLs with Named Credentials and '
        + 'migrate legacy Connected Apps to External Client Apps where appropriate.';

    findings.add(makeFinding(
        scanResultId,
        counter++,
        'Integration',
        'All Integrations',
        'Integration Readiness Below 100%',
        currentState,
        remediation,
        1.0,
        integResult.score < 50 ? 'High' :
        integResult.score < 80 ? 'Medium' :
                                 'Low',
        'Architecture'
    ));
}

       if (findings.size() > 200) {

    List<Scan_Finding__c> limitedFindings =
        new List<Scan_Finding__c>();

    for (Integer i = 0; i < 200; i++) {
        limitedFindings.add(findings[i]);
    }

    findings = limitedFindings;
}

if (!findings.isEmpty()) {
    insert findings;
}
    }

    private static Scan_Finding__c makeFinding(
        Id scanResultId, Integer counter, String category, String className,
        String findingType, String currentState, String remediationAction,
        Decimal effortHours, String priority, String phase
    ) {
        Scan_Finding__c f = new Scan_Finding__c();
        f.Scan_Result__c       = scanResultId;
        f.Name                 = 'F-' + String.valueOf(counter).leftPad(4, '0');
        f.Category__c          = category;
        f.Class_Name__c        = className;
        f.Finding_Type__c      = findingType;
        f.Current_State__c     = currentState;
        f.Remediation_Action__c= remediationAction;
        f.Effort_Hours__c      = effortHours;
        f.Priority__c          = priority;
        f.Phase__c             = phase;
        f.Finding_Status__c    = 'Open';
        return f;
    }

    public static Map<String, Decimal> calcPhaseHours(List<Scan_Finding__c> findings) {
        Decimal p1 = 0, p2 = 0, p3 = 0;
        for (Scan_Finding__c f : findings) {
            Decimal h = f.Effort_Hours__c != null ? f.Effort_Hours__c : 0;
            if (f.Phase__c == 'Quick Win')   p1 += h;
            if (f.Phase__c == 'Refactor')  p2 += h;
            if (f.Phase__c == 'Architecture') p3 += h;
        }
        return new Map<String, Decimal>{'p1' => p1, 'p2' => p2, 'p3' => p3};
    }
}