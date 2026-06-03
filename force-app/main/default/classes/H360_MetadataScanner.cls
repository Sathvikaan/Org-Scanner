/**
 * @class       H360_MetadataScanner
 * @description Scans all custom objects and their custom fields for metadata
 *              quality — specifically whether Description and Help Text are
 *              populated.
 *
 *              Two APIs are used because no single Salesforce API exposes both:
 *              - {@code FieldDefinition} SOQL → reads the actual Description field.
 *              - {@code Schema.DescribeFieldResult.getInlineHelpText()} → reads Help Text.
 *
 *              The scanner's own objects (Scan_Result__c, Scan_Finding__c) are
 *              always excluded so the tool never reports issues with itself.
 *
 *              Called by {@link H360_ScanOrchestrator} via {@link #runScan}.
 *
 * @author      Sathvika
 * @version     3.0
 * @date        2025-01-01
 */
public with sharing class H360_MetadataScanner {

    // ─── CONSTANTS ────────────────────────────────────────────────────────────

    /** @description Category label written to every finding. */
    private static final String CATEGORY = 'Metadata';

    /** @description Status written to every new finding. */
    private static final String STATUS_OPEN = 'Open';

    /**
     * @description Objects that belong to the scanner itself.
     *              These are always excluded from the scan.
     */
    @TestVisible
    private static final Set<String> EXCLUDED_OBJECTS = new Set<String>{
        'Scan_Result__c',
        'Scan_Finding__c'
    };

    /**
     * @description Maximum number of custom objects scanned per transaction.
     *              Keeps SOQL usage within the 100-query governor limit.
     *              (1 EntityDefinition + 1 FieldDefinition per object = 2N+1 total.)
     */
    private static final Integer MAX_OBJECTS = 45;

    /**
     * @description Description coverage below this % generates a finding.
     */
    @TestVisible
    private static final Decimal DESC_THRESHOLD = 80;

    /**
     * @description Help Text coverage below this % generates a finding.
     *              Only applied to objects with 5 or more custom fields.
     */
    @TestVisible
    private static final Decimal HELP_THRESHOLD = 50;

    // ─── INNER CLASSES ────────────────────────────────────────────────────────

    /**
     * @description Top-level result returned to the orchestrator.
     */
    public class MetadataScanResult {

        /** @description Total custom objects evaluated. */
        @AuraEnabled public Integer totalObjects = 0;

        /** @description Total custom fields evaluated across all objects. */
        @AuraEnabled public Integer totalFields = 0;

        /** @description Total fields that have a non-blank Description. */
        @AuraEnabled public Integer fieldsWithDesc = 0;

        /** @description Total fields that have non-blank Help Text. */
        @AuraEnabled public Integer fieldsWithHelpText = 0;

        /** @description Computed readiness score (0–100). */
        @AuraEnabled public Decimal score = 0;

        /** @description One entry per custom object evaluated. */
        @AuraEnabled public List<ObjectDetail> objectDetails = new List<ObjectDetail>();
    }

    /**
     * @description Per-object metadata quality summary.
     */
    public class ObjectDetail {

        /** @description API name of the object (e.g. {@code Invoice__c}). */
        @AuraEnabled public String objectName;

        /** @description Human-readable label of the object. */
        @AuraEnabled public String objectLabel;

        /** @description Total custom fields found on this object. */
        @AuraEnabled public Integer totalFields = 0;

        /** @description Fields that have a non-blank Description. */
        @AuraEnabled public Integer fieldsWithDesc = 0;

        /** @description Fields that have non-blank Help Text. */
        @AuraEnabled public Integer fieldsWithHelpText = 0;

        /** @description Description coverage as a percentage (0–100). */
        @AuraEnabled public Decimal descCoverage = 0;

        /** @description Help Text coverage as a percentage (0–100). */
        @AuraEnabled public Decimal helpTextCoverage = 0;

        /**
         * @description Sample of up to 10 field labels that are missing
         *              Description. Shown in the finding Current_State__c.
         */
        @AuraEnabled public List<String> missingDescFields = new List<String>();

        /**
         * @description Sample of up to 10 field labels that are missing
         *              Help Text. Shown in the finding Current_State__c.
         */
        @AuraEnabled public List<String> missingHelpFields = new List<String>();
    }

    // ─── PUBLIC ENTRY POINT ───────────────────────────────────────────────────

    /**
     * @description Standalone scan — returns results without saving findings.
     *              Called by H360_ScanOrchestrator for scoring.
     *
     * @return  A fully populated {@link MetadataScanResult}.
     */
    @AuraEnabled
    public static MetadataScanResult scan() {
        return buildScanResult();
    }

    /**
     * @description Runs the full metadata quality scan. Saves all
     *              {@link Scan_Finding__c} records and returns the
     *              computed Metadata readiness score.
     *
     *              Called by {@link H360_ScanOrchestrator}.
     *
     * @param  scanResultId  Id of the parent {@link Scan_Result__c}.
     * @return               Computed Metadata score between 0 and 100.
     */
    @AuraEnabled
    public static Decimal runScan(Id scanResultId) {

        MetadataScanResult result = buildScanResult();

        List<Scan_Finding__c> findings =
            buildFindings(scanResultId, result);

        if (!findings.isEmpty()) {
            try {
                insert findings;
            } catch (DmlException dex) {
                System.debug(LoggingLevel.ERROR,
                    'H360_MetadataScanner.runScan: DML insert failed. '
                    + dex.getMessage());
            }
        }

        return result.score;
    }

    // ─── SCAN LOGIC ───────────────────────────────────────────────────────────

    /**
     * @description Queries all eligible custom objects, evaluates each one,
     *              and returns an aggregated {@link MetadataScanResult}.
     *
     * @return  A fully populated {@link MetadataScanResult}.
     */
    @TestVisible
    private static MetadataScanResult buildScanResult() {

        MetadataScanResult result = new MetadataScanResult();

        // ── Step 1: Load all custom objects ───────────────────────────────────
        List<EntityDefinition> entities = [
            SELECT QualifiedApiName, Label
            FROM   EntityDefinition
            WHERE  IsCustomizable        = true
            AND    QualifiedApiName      LIKE '%__c'
            ORDER BY QualifiedApiName
            LIMIT  :MAX_OBJECTS
        ];

        // ── Step 2: Evaluate each object ──────────────────────────────────────
        for (EntityDefinition entity : entities) {

            // Never scan the scanner's own objects
            if (EXCLUDED_OBJECTS.contains(entity.QualifiedApiName)) {
                continue;
            }

            result.totalObjects++;

            ObjectDetail od = evaluateObject(entity);
            result.objectDetails.add(od);

            // Accumulate org-wide totals
            result.totalFields        += od.totalFields;
            result.fieldsWithDesc     += od.fieldsWithDesc;
            result.fieldsWithHelpText += od.fieldsWithHelpText;
        }

        // ── Step 3: Compute the overall score ─────────────────────────────────
        result.score = computeScore(result);

        return result;
    }

    /**
     * @description Evaluates a single custom object using two Salesforce APIs:
     *
     *              1. {@code FieldDefinition} SOQL — the only standard SOQL object
     *                 that exposes the actual Description field on a custom field.
     *                 Note: {@code InlineHelpText} is NOT available on
     *                 {@code FieldDefinition} in standard SOQL; it is only
     *                 accessible via the Tooling API.
     *
     *              2. {@code Schema.DescribeFieldResult.getInlineHelpText()} —
     *                 the standard Apex Describe method that returns Help Text.
     *                 Note: {@code Schema.describe} does NOT expose Description;
     *                 only Help Text is available this way.
     *
     *              Merging both gives a complete picture: Description from SOQL,
     *              Help Text from Schema describe.
     *
     * @param  entity  The {@code EntityDefinition} row for the object to evaluate.
     * @return         A populated {@link ObjectDetail}.
     */
    @TestVisible
    private static ObjectDetail evaluateObject(EntityDefinition entity) {

        ObjectDetail od = new ObjectDetail();
        od.objectName  = entity.QualifiedApiName;
        od.objectLabel = entity.Label;

        try {

            // ── 1: Get Description values via FieldDefinition SOQL ────────────
            //   FieldDefinition.Description    ✅ available in standard SOQL
            //   FieldDefinition.InlineHelpText ❌ NOT available in standard SOQL
            //                                     (only in Tooling API)
            List<FieldDefinition> fieldDefs = [
                SELECT QualifiedApiName,
                       Label,
                       Description
                FROM   FieldDefinition
                WHERE  EntityDefinition.QualifiedApiName = :entity.QualifiedApiName
                AND    QualifiedApiName LIKE '%__c'
            ];

            // Build a map: lowercase API name → Description string
            Map<String, String> descByApiName  = new Map<String, String>();
            Map<String, String> labelByApiName = new Map<String, String>();

            for (FieldDefinition fd : fieldDefs) {
                String key = fd.QualifiedApiName.toLowerCase();
                descByApiName.put(key,  fd.Description);
                labelByApiName.put(key, fd.Label);
            }

            // ── 2: Get Help Text via Schema.describe ──────────────────────────
            //   Schema.DescribeFieldResult.getInlineHelpText() ✅
            //   Schema.DescribeFieldResult has NO method for Description ❌
            Map<String, String> helpByApiName = new Map<String, String>();

            Schema.SObjectType objType =
                Schema.getGlobalDescribe().get(entity.QualifiedApiName);

            if (objType != null) {
                Schema.DescribeSObjectResult objDescribe = objType.getDescribe();
                Map<String, Schema.SObjectField> fieldMap =
                    objDescribe.fields.getMap();

                for (String apiNameLower : fieldMap.keySet()) {
                    if (!apiNameLower.endsWith('__c')) continue;

                    Schema.DescribeFieldResult dfr =
                        fieldMap.get(apiNameLower).getDescribe();

                    // getInlineHelpText() is the correct method for Help Text
                    String helpText = dfr.getInlineHelpText();
                    helpByApiName.put(apiNameLower, helpText);
                }
            }

            // ── 3: Combine both data sources per field ────────────────────────
            for (FieldDefinition fd : fieldDefs) {

                String  key     = fd.QualifiedApiName.toLowerCase();
                String  descVal = descByApiName.get(key);
                String  helpVal = helpByApiName.get(key);
                String  lbl     = labelByApiName.get(key);

                Boolean hasDesc = String.isNotBlank(descVal);
                Boolean hasHelp = String.isNotBlank(helpVal);

                od.totalFields++;

                if (hasDesc) {
                    od.fieldsWithDesc++;
                } else if (od.missingDescFields.size() < 10) {
                    od.missingDescFields.add(lbl + ' (' + fd.QualifiedApiName + ')');
                }

                if (hasHelp) {
                    od.fieldsWithHelpText++;
                } else if (od.missingHelpFields.size() < 10) {
                    od.missingHelpFields.add(lbl + ' (' + fd.QualifiedApiName + ')');
                }
            }

        } catch (Exception ex) {
            System.debug(LoggingLevel.ERROR,
                'H360_MetadataScanner.evaluateObject: failed for '
                + entity.QualifiedApiName + '. ' + ex.getMessage());
        }

        // ── 4: Compute coverage percentages ───────────────────────────────────
        if (od.totalFields > 0) {
            od.descCoverage =
                ((Decimal) od.fieldsWithDesc     / od.totalFields * 100)
                .setScale(1);
            od.helpTextCoverage =
                ((Decimal) od.fieldsWithHelpText / od.totalFields * 100)
                .setScale(1);
        } else {
            // No custom fields found — treat as fully covered
            od.descCoverage     = 100;
            od.helpTextCoverage = 100;
        }

        return od;
    }

    // ─── FINDING BUILDER ──────────────────────────────────────────────────────

    /**
     * @description Converts a completed {@link MetadataScanResult} into
     *              {@link Scan_Finding__c} records — one per issue type
     *              per object.
     *
     *              Finding types produced:
     *              - Poor Field Description Coverage (one per object below threshold)
     *              - Poor Field Help Text Coverage   (one per object below threshold,
     *                                                only for objects with 5+ fields)
     *
     * @param  scanResultId  Id of the parent {@link Scan_Result__c}.
     * @param  result        The completed {@link MetadataScanResult}.
     * @return               List of unsaved {@link Scan_Finding__c} records.
     */
    @TestVisible
    private static List<Scan_Finding__c> buildFindings(
        Id                 scanResultId,
        MetadataScanResult result
    ) {
        List<Scan_Finding__c> findings = new List<Scan_Finding__c>();

        for (ObjectDetail od : result.objectDetails) {

            if (od.totalFields == 0) continue;

            // ── FINDING 1: Poor Description coverage ──────────────────────────
            if (od.descCoverage < DESC_THRESHOLD) {

                Integer missing     = od.totalFields - od.fieldsWithDesc;
                String  priority    = od.descCoverage < 20 ? 'High' : 'Medium';

                // (missing * 5 minutes) converted to hours, rounded to 1 decimal
                Decimal effortHours =
                    ((Decimal)(missing * 5) / 60).setScale(1);
                effortHours = effortHours < 0.1 ? 0.1 : effortHours;

                Integer extraCount  = missing - od.missingDescFields.size();
                String  sampleList  = od.missingDescFields.isEmpty()
                    ? 'See Object Manager for the full list'
                    : String.join(od.missingDescFields, ', ')
                      + (extraCount > 0 ? ' ... and ' + extraCount + ' more' : '');

                findings.add(new Scan_Finding__c(
                    Scan_Result__c        = scanResultId,
                    Category__c           = CATEGORY,
                    Class_Name__c         = od.objectName,
                    Finding_Type__c       = 'Poor Field Description Coverage',
                    Current_State__c      = od.fieldsWithDesc + ' of ' + od.totalFields
                                          + ' custom fields on ' + od.objectLabel
                                          + ' have Descriptions ('
                                          + od.descCoverage + '%). '
                                          + 'Fields missing Descriptions: '
                                          + sampleList + '.',
                    Remediation_Action__c = 'Go to Setup → Object Manager → '
                                          + od.objectLabel
                                          + ' → Fields & Relationships → '
                                          + 'edit each field → add a plain-English '
                                          + 'Description explaining what the field stores. '
                                          + missing + ' fields need descriptions. '
                                          + 'Agents use Descriptions to understand '
                                          + 'the purpose of each field.',
                    Effort_Hours__c       = effortHours,
                    Priority__c           = priority,
                    Phase__c              = 'Quick Win',
                    Finding_Status__c     = STATUS_OPEN
                ));
            }

            // ── FINDING 2: Poor Help Text coverage ────────────────────────────
            // Only flagged for objects with 5 or more custom fields —
            // very small objects (1-4 fields) are usually self-explanatory
            if (od.totalFields >= 5 && od.helpTextCoverage < HELP_THRESHOLD) {

                Integer missing     = od.totalFields - od.fieldsWithHelpText;

                // (missing * 3 minutes) converted to hours, rounded to 1 decimal
                Decimal effortHours =
                    ((Decimal)(missing * 3) / 60).setScale(1);
                effortHours = effortHours < 0.1 ? 0.1 : effortHours;

                Integer extraCount  = missing - od.missingHelpFields.size();
                String  sampleList  = od.missingHelpFields.isEmpty()
                    ? 'See Object Manager for the full list'
                    : String.join(od.missingHelpFields, ', ')
                      + (extraCount > 0 ? ' ... and ' + extraCount + ' more' : '');

                findings.add(new Scan_Finding__c(
                    Scan_Result__c        = scanResultId,
                    Category__c           = CATEGORY,
                    Class_Name__c         = od.objectName,
                    Finding_Type__c       = 'Poor Field Help Text Coverage',
                    Current_State__c      = od.fieldsWithHelpText + ' of ' + od.totalFields
                                          + ' custom fields on ' + od.objectLabel
                                          + ' have Help Text ('
                                          + od.helpTextCoverage + '%). '
                                          + 'Fields missing Help Text: '
                                          + sampleList + '.',
                    Remediation_Action__c = 'Go to Setup → Object Manager → '
                                          + od.objectLabel
                                          + ' → Fields & Relationships → '
                                          + 'edit each field → add Help Text '
                                          + '(max 510 characters). '
                                          + missing + ' fields need Help Text. '
                                          + 'Agentforce uses Help Text as runtime '
                                          + 'hints when populating or reading field values.',
                    Effort_Hours__c       = effortHours,
                    Priority__c           = 'Low',
                    Phase__c              = 'Quick Win',
                    Finding_Status__c     = STATUS_OPEN
                ));
            }
        }

        return findings;
    }

    // ─── SCORE CALCULATION ────────────────────────────────────────────────────

    /**
     * @description Computes the Metadata readiness score (0–100).
     *
     *              Formula (weights sum to 100%):
     *              - Description coverage : 60%
     *              - Help Text coverage   : 40%
     *
     *              Returns 100 when no custom fields are found — an org with no
     *              custom objects has no metadata quality debt.
     *
     * @param  result  The completed {@link MetadataScanResult}.
     * @return         Score between 0 and 100 inclusive.
     */
    @TestVisible
    private static Decimal computeScore(MetadataScanResult result) {

        if (result.totalFields == 0) {
            return 100;
        }

        Decimal descPct =
            ((Decimal) result.fieldsWithDesc     / result.totalFields * 100);
        Decimal helpPct =
            ((Decimal) result.fieldsWithHelpText / result.totalFields * 100);

        Decimal raw = (descPct * 0.60) + (helpPct * 0.40);

        return Math.max(0, Math.min(100, raw.setScale(1)));
    }
}