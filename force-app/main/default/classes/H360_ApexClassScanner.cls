public with sharing class H360_ApexClassScanner {

    public class ApexScanResult {
        public Integer totalClasses         = 0;
        public Integer withInvocable        = 0;
        public Integer withAuraEnabled      = 0;
        public Integer withRestResource     = 0;
        public Integer withDescription      = 0;
        public Integer withSoqlInLoops      = 0;
        public Integer withHardcodedUrls    = 0;
        public Integer withGoodCoverage     = 0;
        public Integer withNamedCredentials = 0;
        public List<FindingDetail> findings = new List<FindingDetail>();
        public Decimal score                = 0;
    }

    public class FindingDetail {
        public String  className;
        public Boolean hasInvocable;
        public Boolean hasAuraEnabled;
        public Boolean hasRestResource;     
        public Boolean hasDescription;
        public Boolean hasSoqlInLoop;
        public Boolean hasHardcodedUrl;
        public Boolean hasGoodCoverage;
        public Boolean usesNamedCredentials;
        public Decimal coveragePct;
    }

    public static ApexScanResult scan() {
        ApexScanResult result = new ApexScanResult();

        Map<String, Decimal> coverageMap = fetchCoverageViaToolingApi();

        List<ApexClass> classes = [
            SELECT Id, Name, Body, LengthWithoutComments
            FROM ApexClass
            WHERE NamespacePrefix = null
            AND Status = 'Active'
            AND IsValid = true
            // LIMIT 500
        ];

        for (ApexClass cls : classes) {
    String body = cls.Body != null ? cls.Body : '';

    // Skip test classes — by name (ends with 'test') OR by annotation
    if (isTestClass(cls.Name, body)) {
        continue;
    }

            result.totalClasses++;

            FindingDetail detail        = new FindingDetail();
            detail.className            = cls.Name;
            detail.hasInvocable         = body.containsIgnoreCase('@InvocableMethod');
            detail.hasAuraEnabled       = body.containsIgnoreCase('@AuraEnabled');
            detail.hasRestResource      = body.containsIgnoreCase('@RestResource');
            detail.hasDescription       = hasJavadoc(body);
            detail.hasSoqlInLoop        = hasSoqlInsideLoop(body);
            detail.hasHardcodedUrl      = hasHardcodedEndpoint(body);
            detail.usesNamedCredentials = body.containsIgnoreCase('callout:');
            detail.coveragePct          = coverageMap.containsKey(cls.Name)
                                          ? coverageMap.get(cls.Name) : 0;
            detail.hasGoodCoverage      = detail.coveragePct >= 75;

            if (detail.hasInvocable)         result.withInvocable++;
            if (detail.hasAuraEnabled)       result.withAuraEnabled++;
            if (detail.hasRestResource)      result.withRestResource++;
            if (detail.hasDescription)       result.withDescription++;
            if (detail.hasSoqlInLoop)        result.withSoqlInLoops++;
            if (detail.hasHardcodedUrl)      result.withHardcodedUrls++;
            if (detail.hasGoodCoverage)      result.withGoodCoverage++;
            if (detail.usesNamedCredentials) result.withNamedCredentials++;

            result.findings.add(detail);
        }

        result.score = calculateScore(result);
        return result;
    }

    // ── Test class detection ───────────────────────────────────────────
    // ── Test class detection ───────────────────────────────────────────
private static Boolean isTestClass(String className, String body) {
    // Primary check: class name ends with 'test' (case-insensitive)
    if (String.isNotBlank(className) && className.toLowerCase().endsWith('test')) {
        return true;
    }

    // Fallback: annotation-based detection for classes not following
    // the naming convention
    if (String.isBlank(body)) return false;
    String  lower      = body.toLowerCase();
    Integer firstBrace = lower.indexOf('{');
    String  header     = firstBrace > 0
        ? lower.substring(0, firstBrace)
        : lower.substring(0, Math.min(500, lower.length()));
    return header.contains('@istest') || header.contains('@testclass');
}

    // ── Code coverage via Tooling API ──────────────────────────────────
    private static Map<String, Decimal> fetchCoverageViaToolingApi() {
        Map<String, Decimal> coverageMap = new Map<String, Decimal>();

        String sessionId = UserInfo.getSessionId();
        if (String.isBlank(sessionId)) return coverageMap;

        String baseUrl  = URL.getOrgDomainUrl().toExternalForm();
        String soql     = 'SELECT+ApexClassOrTrigger.Name,NumLinesCovered,NumLinesUncovered'
                        + '+FROM+ApexCodeCoverageAggregate+LIMIT+500';
        String endpoint = baseUrl + '/services/data/v59.0/tooling/query/?q=' + soql;

        HttpRequest req = new HttpRequest();
        req.setEndpoint(endpoint);
        req.setMethod('GET');
        req.setHeader('Authorization', 'Bearer ' + sessionId);
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(20000);

        try {
            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() == 200) {
                Map<String, Object> responseMap =
                    (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                List<Object> records = (List<Object>) responseMap.get('records');
                if (records == null) return coverageMap;

                for (Object rec : records) {
                    Map<String, Object> row      = (Map<String, Object>) rec;
                    Map<String, Object> classRef = (Map<String, Object>) row.get('ApexClassOrTrigger');
                    if (classRef == null) continue;

                    String  className  = (String) classRef.get('Name');
                    Integer covered    = row.get('NumLinesCovered')   != null
                        ? Integer.valueOf(String.valueOf(row.get('NumLinesCovered')))   : 0;
                    Integer uncovered  = row.get('NumLinesUncovered') != null
                        ? Integer.valueOf(String.valueOf(row.get('NumLinesUncovered'))) : 0;
                    Integer totalLines = covered + uncovered;

                    if (String.isNotBlank(className) && totalLines > 0) {
                        coverageMap.put(className, ((Decimal) covered / totalLines * 100).setScale(1));
                    }
                }
            }
        } catch (Exception ex) {
            System.debug(LoggingLevel.WARN,
                'H360_ApexClassScanner: coverage fetch failed — ' + ex.getMessage());
        }

        return coverageMap;
    }

    // ── Javadoc check ─────────────────────────────────────────────────
    private static Boolean hasJavadoc(String body) {
        return body != null && body.contains('/**') && body.contains('*/');
    }

    // ── SOQL-in-loop detection ─────────────────────────────────────────
    // Uses Integer char codes instead of char type (Apex has no char type)
    // OPEN_BRACE = 123 ({)   CLOSE_BRACE = 125 (})
    private static Boolean hasSoqlInsideLoop(String body) {
        if (String.isBlank(body)) return false;

        String cleaned = stripStringLiterals(body);
        cleaned        = stripComments(cleaned);
        String lower   = cleaned.toLowerCase();
        Integer len    = lower.length();

        // ASCII codes — Apex charAt() returns Integer
        final Integer OPEN_BRACE  = 123; // {
        final Integer CLOSE_BRACE = 125; // }
        final Integer OPEN_BRACKET= 91;  // [
        final Integer CHAR_D      = 100; // d

        Integer braceDepth    = 0;
        Integer loopOpenDepth = -1;

        Integer i = 0;
        while (i < len) {
            Integer charCode = lower.charAt(i);

            // ── Track brace depth ──────────────────────────────────────
            if (charCode == OPEN_BRACE) {
                braceDepth++;
                i++;
                continue;
            }
            if (charCode == CLOSE_BRACE) {
                braceDepth--;
                if (loopOpenDepth != -1 && braceDepth <= loopOpenDepth) {
                    loopOpenDepth = -1;
                }
                i++;
                continue;
            }

            // ── Detect loop keywords ───────────────────────────────────
            if (i + 3 < len) {
                String peek = lower.substring(i, Math.min(i + 7, len));
                Boolean isLoop =
                    peek.startsWith('for(')    ||
                    peek.startsWith('for (')   ||
                    peek.startsWith('while(')  ||
                    peek.startsWith('while (') ||
                    peek.startsWith('do{')     ||
                    peek.startsWith('do {');

                if (isLoop) {
                    loopOpenDepth = braceDepth;
                    i += 3;
                    continue;
                }
            }

            // ── Check for SOQL only when inside a loop body ────────────
            if (loopOpenDepth != -1 && braceDepth > loopOpenDepth) {

                // Check for [SELECT
                if (charCode == OPEN_BRACKET && i + 7 <= len) {
                    String afterBracket = lower.substring(i + 1, Math.min(i + 10, len)).trim();
                    if (afterBracket.startsWith('select')) {
                        return true;
                    }
                }

                // Check for Database.query(
                if (charCode == CHAR_D && i + 15 <= len) {
                    String ahead = lower.substring(i, Math.min(i + 16, len));
                    if (ahead.startsWith('database.query(') ||
                        ahead.startsWith('database.query (')) {
                        return true;
                    }
                }
            }

            i++;
        }

        return false;
    }

    // ── Strip string literals ──────────────────────────────────────────
    // Replaces content inside single quotes with spaces
    // Apex charAt() returns Integer so all comparisons use Integer codes
    private static String stripStringLiterals(String input) {
        if (String.isBlank(input)) return input;

        final Integer SINGLE_QUOTE = 39;  // '
        final Integer BACKSLASH    = 92;  // \

        String  result   = '';
        Boolean inString = false;
        Boolean escaped  = false;
        Integer len      = input.length();

        for (Integer i = 0; i < len; i++) {
            Integer code = input.charAt(i);
            String  ch   = input.substring(i, i + 1);

            if (inString) {
                if (escaped) {
                    result  += ' ';
                    escaped  = false;
                } else if (code == BACKSLASH) {
                    result  += ' ';
                    escaped  = true;
                } else if (code == SINGLE_QUOTE) {
                    result  += ch;
                    inString = false;
                } else {
                    result += ' ';
                }
            } else {
                if (code == SINGLE_QUOTE) {
                    result  += ch;
                    inString = true;
                } else {
                    result += ch;
                }
            }
        }
        return result;
    }

    // ── Strip comments ─────────────────────────────────────────────────
    private static String stripComments(String input) {
        if (String.isBlank(input)) return input;
        String result = input.replaceAll('/\\*[\\s\\S]*?\\*/', ' ');
        result        = result.replaceAll('//[^\n\r]*', ' ');
        return result;
    }

    // ── Hardcoded URL detection ────────────────────────────────────────
    private static Boolean hasHardcodedEndpoint(String body) {
        if (String.isBlank(body)) return false;
        String lower = body.toLowerCase();

        if (!lower.contains('https://') && !lower.contains('http://')) return false;

        String cleaned = stripComments(lower);

        Boolean hasHttp     = cleaned.contains('https://') || cleaned.contains('http://');
        Boolean usesCallout = cleaned.contains('callout:');

        if (!hasHttp) return false;

        if (usesCallout) {
            Integer httpIdx = cleaned.indexOf('https://');
            if (httpIdx == -1) httpIdx = cleaned.indexOf('http://');
            if (httpIdx != -1) {
                Integer lookback = Math.max(0, httpIdx - 30);
                String  context  = cleaned.substring(lookback, httpIdx);
                if (!context.contains('callout')) {
                    return true;
                }
            }
            return false;
        }

        return true;
    }

    // ── Scoring ────────────────────────────────────────────────────────
    private static Decimal calculateScore(ApexScanResult r) {
        if (r.totalClasses == 0) return 100;
        Decimal total = r.totalClasses;
        return (
            (r.withInvocable             / total * 100 * 0.30) +
            ((total - r.withSoqlInLoops) / total * 100 * 0.20) +
            (r.withDescription           / total * 100 * 0.20) +
            (r.withGoodCoverage          / total * 100 * 0.20) +
            (r.withNamedCredentials      / total * 100 * 0.10)
        ).setScale(1);
    }
}