/**

* @class       H360_PdfService

* @description Generates the Headless 360 readiness PDF using Blob.toPdf().

* @author      Shailendar

* @version     5.0

* @date        2025-01-01

*/

public with sharing class H360_PdfService {
 
    private static final Integer SVG_W = 540;

    private static final Integer SVG_H = 480;

    private static final Integer CX    = 270;

    private static final Integer CY    = 240;

    private static final Integer R     = 150;
 
    @AuraEnabled

    public static String generatePdfReport(Id scanResultId) {
 
        Scan_Result__c sr = [

            SELECT Id, Apex_Score__c, Flow_Score__c,

                   Metadata_Score__c, Integration_Score__c,

                   Overall_Score__c, Org_Name__c, Scan_Date__c

            FROM   Scan_Result__c

            WHERE  Id = :scanResultId

            LIMIT  1

        ];
 
        Decimal apexScore    = sr.Apex_Score__c        != null ? sr.Apex_Score__c        : 0;

        Decimal flowScore    = sr.Flow_Score__c        != null ? sr.Flow_Score__c        : 0;

        Decimal metaScore    = sr.Metadata_Score__c    != null ? sr.Metadata_Score__c    : 0;

        Decimal integScore   = sr.Integration_Score__c != null ? sr.Integration_Score__c : 0;

        Decimal overallScore = sr.Overall_Score__c     != null ? sr.Overall_Score__c     : 0;
 
        String overallColor = scoreHex(overallScore);

        String overallLabel = overallScore >= 75 ? 'Headless Ready'

                            : overallScore >= 50 ? 'Needs Work'

                            : 'Significant Work Required';
 
        String scanDateStr = sr.Scan_Date__c != null

            ? sr.Scan_Date__c.format('MMMM d, yyyy') : 'N/A';
 
        String svgChart = buildSvgChart(apexScore, flowScore, metaScore, integScore);
 
        String html = buildHtml(

            sr.Org_Name__c, scanDateStr,

            overallScore, overallColor, overallLabel,

            apexScore, flowScore, metaScore, integScore,

            svgChart

        );
 
        Blob pdfBlob = Blob.toPdf(html);
 
        ContentVersion cv = new ContentVersion();

        cv.Title          = 'Headless360_Report';

        cv.PathOnClient   = 'Headless360_Report.pdf';

        cv.VersionData    = pdfBlob;

        insert cv;
 
        cv = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id];
 
        return URL.getOrgDomainUrl().toExternalForm()

            + '/sfc/servlet.shepherd/document/download/'

            + cv.ContentDocumentId;

    }
 
    // ─── SVG chart builder ────────────────────────────────────────────────────
 
    private static String buildSvgChart(

        Decimal apexVal,

        Decimal flowVal,

        Decimal metaVal,

        Decimal integVal

    ) {

        Decimal apexClamped  = Math.min(100, Math.max(0, apexVal  != null ? apexVal  : 0));

        Decimal flowClamped  = Math.min(100, Math.max(0, flowVal  != null ? flowVal  : 0));

        Decimal metaClamped  = Math.min(100, Math.max(0, metaVal  != null ? metaVal  : 0));

        Decimal integClamped = Math.min(100, Math.max(0, integVal != null ? integVal : 0));
 
        // Two-step Decimal → Integer (Apex cannot chain .intValue() on arithmetic)

        Decimal apexRadDec  = (apexClamped  / 100) * R;

        Decimal flowRadDec  = (flowClamped  / 100) * R;

        Decimal metaRadDec  = (metaClamped  / 100) * R;

        Decimal integRadDec = (integClamped / 100) * R;
 
        Integer aR = apexRadDec.intValue();

        Integer fR = flowRadDec.intValue();

        Integer mR = metaRadDec.intValue();

        Integer iR = integRadDec.intValue();
 
        Integer aY = CY - aR;

        Integer fX = CX + fR;

        Integer mY = CY + mR;

        Integer iX = CX - iR;
 
        // Grid levels

        Integer g1 = 38;

        Integer g2 = 75;

        Integer g3 = 113;

        Integer g4 = R;
 
        // Pre-build all label strings (avoid method calls inside concatenation)

        String apexFmt    = fmtScore(apexClamped);

        String flowFmt    = fmtScore(flowClamped);

        String metaFmt    = fmtScore(metaClamped);

        String integFmt   = fmtScore(integClamped);

        String apexColor  = scoreHex(apexClamped);

        String flowColor  = scoreHex(flowClamped);

        String metaColor  = scoreHex(metaClamped);

        String integColor = scoreHex(integClamped);

        String apexLabel  = apexFmt  + '/100';

        String flowLabel  = flowFmt  + '/100';

        String metaLabel  = metaFmt  + '/100';

        String integLabel = integFmt + '/100';
 
        // Pre-compute all coordinate expressions as named integers

        // (avoids any inline arithmetic inside string concatenation)

        Integer gridTop1    = CY - g1;

        Integer gridRight1  = CX + g1;

        Integer gridBot1    = CY + g1;

        Integer gridLeft1   = CX - g1;
 
        Integer gridTop2    = CY - g2;

        Integer gridRight2  = CX + g2;

        Integer gridBot2    = CY + g2;

        Integer gridLeft2   = CX - g2;
 
        Integer gridTop3    = CY - g3;

        Integer gridRight3  = CX + g3;

        Integer gridBot3    = CY + g3;

        Integer gridLeft3   = CX - g3;
 
        Integer gridTop4    = CY - g4;

        Integer gridRight4  = CX + g4;

        Integer gridBot4    = CY + g4;

        Integer gridLeft4   = CX - g4;
 
        Integer axisUp      = CY - R;

        Integer axisRight   = CX + R;

        Integer axisDown    = CY + R;

        Integer axisLeft    = CX - R;
 
        Integer dotR        = 6;
 
        Integer aDotTop     = aY - dotR;

        Integer aDotRight   = CX + dotR;

        Integer aDotBot     = aY + dotR;

        Integer aDotLeft    = CX - dotR;
 
        Integer fDotTop     = CY - dotR;

        Integer fDotRight   = fX + dotR;

        Integer fDotBot     = CY + dotR;

        Integer fDotLeft    = fX - dotR;
 
        Integer mDotTop     = mY - dotR;

        Integer mDotRight   = CX + dotR;

        Integer mDotBot     = mY + dotR;

        Integer mDotLeft    = CX - dotR;
 
        Integer iDotTop     = CY - dotR;

        Integer iDotRight   = iX + dotR;

        Integer iDotBot     = CY + dotR;

        Integer iDotLeft    = iX - dotR;
 
        Integer lvlX        = CX + 5;

        Integer lvl1Y       = CY - g1 + 4;

        Integer lvl2Y       = CY - g2 + 4;

        Integer lvl3Y       = CY - g3 + 4;

        Integer lvl4Y       = CY - g4 + 4;
 
        Integer apexLblY1   = CY - R - 24;

        Integer apexLblY2   = CY - R - 7;

        Integer flowLblX    = CX + R + 14;

        Integer metaLblY1   = CY + R + 22;

        Integer metaLblY2   = CY + R + 38;

        Integer integLblX   = CX - R - 14;
 
        // Build SVG — every coordinate is a named Integer variable

        String s = '';
 
        s += '<svg xmlns="http://www.w3.org/2000/svg"';

        s += ' width="540" height="480"';

        s += ' viewBox="0 0 540 480">';
 
        // White background rect

        s += '<rect x="0" y="0" width="540" height="480" fill="#ffffff"/>';
 
        // Grid level 1

        s += '<path d="M ' + CX + ' ' + gridTop1;

        s += ' L ' + gridRight1 + ' ' + CY;

        s += ' L ' + CX + ' ' + gridBot1;

        s += ' L ' + gridLeft1 + ' ' + CY;

        s += ' Z" fill="none" stroke="#f1f5f9" stroke-width="1"/>';
 
        // Grid level 2

        s += '<path d="M ' + CX + ' ' + gridTop2;

        s += ' L ' + gridRight2 + ' ' + CY;

        s += ' L ' + CX + ' ' + gridBot2;

        s += ' L ' + gridLeft2 + ' ' + CY;

        s += ' Z" fill="none" stroke="#e2e8f0" stroke-width="1"/>';
 
        // Grid level 3

        s += '<path d="M ' + CX + ' ' + gridTop3;

        s += ' L ' + gridRight3 + ' ' + CY;

        s += ' L ' + CX + ' ' + gridBot3;

        s += ' L ' + gridLeft3 + ' ' + CY;

        s += ' Z" fill="none" stroke="#cbd5e1" stroke-width="1.5"/>';
 
        // Grid level 4 (outer boundary)

        s += '<path d="M ' + CX + ' ' + gridTop4;

        s += ' L ' + gridRight4 + ' ' + CY;

        s += ' L ' + CX + ' ' + gridBot4;

        s += ' L ' + gridLeft4 + ' ' + CY;

        s += ' Z" fill="none" stroke="#94a3b8" stroke-width="1.5"/>';
 
        // Axis spokes

        s += '<path d="M ' + CX + ' ' + CY + ' L ' + CX + ' ' + axisUp    + '" fill="none" stroke="#d1d5db" stroke-width="1.5"/>';

        s += '<path d="M ' + CX + ' ' + CY + ' L ' + axisRight + ' ' + CY + '" fill="none" stroke="#d1d5db" stroke-width="1.5"/>';

        s += '<path d="M ' + CX + ' ' + CY + ' L ' + CX + ' ' + axisDown  + '" fill="none" stroke="#d1d5db" stroke-width="1.5"/>';

        s += '<path d="M ' + CX + ' ' + CY + ' L ' + axisLeft  + ' ' + CY + '" fill="none" stroke="#d1d5db" stroke-width="1.5"/>';
 
        // Data polygon

        s += '<path d="M ' + CX + ' ' + aY;

        s += ' L ' + fX + ' ' + CY;

        s += ' L ' + CX + ' ' + mY;

        s += ' L ' + iX + ' ' + CY;

        s += ' Z" fill="#6366f1" fill-opacity="0.25" stroke="#6366f1" stroke-width="2.5"/>';
 
        // Apex dot (diamond)

        s += '<path d="M ' + CX + ' ' + aDotTop;

        s += ' L ' + aDotRight + ' ' + aY;

        s += ' L ' + CX + ' ' + aDotBot;

        s += ' L ' + aDotLeft + ' ' + aY;

        s += ' Z" fill="#6366f1" stroke="#ffffff" stroke-width="2"/>';
 
        // Flow dot (diamond)

        s += '<path d="M ' + fX + ' ' + fDotTop;

        s += ' L ' + fDotRight + ' ' + CY;

        s += ' L ' + fX + ' ' + fDotBot;

        s += ' L ' + fDotLeft + ' ' + CY;

        s += ' Z" fill="#6366f1" stroke="#ffffff" stroke-width="2"/>';
 
        // Metadata dot (diamond)

        s += '<path d="M ' + CX + ' ' + mDotTop;

        s += ' L ' + mDotRight + ' ' + mY;

        s += ' L ' + CX + ' ' + mDotBot;

        s += ' L ' + mDotLeft + ' ' + mY;

        s += ' Z" fill="#6366f1" stroke="#ffffff" stroke-width="2"/>';
 
        // Integration dot (diamond)

        s += '<path d="M ' + iX + ' ' + iDotTop;

        s += ' L ' + iDotRight + ' ' + CY;

        s += ' L ' + iX + ' ' + iDotBot;

        s += ' L ' + iDotLeft + ' ' + CY;

        s += ' Z" fill="#6366f1" stroke="#ffffff" stroke-width="2"/>';
 
        // Grid level numbers

        s += '<text x="' + lvlX + '" y="' + lvl1Y + '" font-family="Arial" font-size="9" fill="#94a3b8">25</text>';

        s += '<text x="' + lvlX + '" y="' + lvl2Y + '" font-family="Arial" font-size="9" fill="#94a3b8">50</text>';

        s += '<text x="' + lvlX + '" y="' + lvl3Y + '" font-family="Arial" font-size="9" fill="#94a3b8">75</text>';

        s += '<text x="' + lvlX + '" y="' + lvl4Y + '" font-family="Arial" font-size="9" fill="#94a3b8">100</text>';
 
        // Apex label

        s += '<text x="' + CX + '" y="' + apexLblY1 + '" text-anchor="middle" font-family="Arial" font-size="14" font-weight="bold" fill="#111827">Apex</text>';

        s += '<text x="' + CX + '" y="' + apexLblY2 + '" text-anchor="middle" font-family="Arial" font-size="12" fill="' + apexColor + '">' + apexLabel + '</text>';
 
        // Flow label

        s += '<text x="' + flowLblX + '" y="' + (CY - 8) + '" text-anchor="start" font-family="Arial" font-size="14" font-weight="bold" fill="#111827">Flow</text>';

        s += '<text x="' + flowLblX + '" y="' + (CY + 9) + '" text-anchor="start" font-family="Arial" font-size="12" fill="' + flowColor + '">' + flowLabel + '</text>';
 
        // Metadata label

        s += '<text x="' + CX + '" y="' + metaLblY1 + '" text-anchor="middle" font-family="Arial" font-size="14" font-weight="bold" fill="#111827">Metadata</text>';

        s += '<text x="' + CX + '" y="' + metaLblY2 + '" text-anchor="middle" font-family="Arial" font-size="12" fill="' + metaColor + '">' + metaLabel + '</text>';
 
        // Integration label

        s += '<text x="' + integLblX + '" y="' + (CY - 8) + '" text-anchor="end" font-family="Arial" font-size="14" font-weight="bold" fill="#111827">Integration</text>';

        s += '<text x="' + integLblX + '" y="' + (CY + 9) + '" text-anchor="end" font-family="Arial" font-size="12" fill="' + integColor + '">' + integLabel + '</text>';
 
        s += '</svg>';
 
        return s;

    }
 
    // ─── HTML builder ─────────────────────────────────────────────────────────
 
    private static String buildHtml(

        String  orgName,

        String  scanDate,

        Decimal overallScore,

        String  overallColor,

        String  overallLabel,

        Decimal apexScore,

        Decimal flowScore,

        Decimal metaScore,

        Decimal integScore,

        String  svgChart

    ) {

        String scoreRows  = buildRow('Apex Readiness',     apexScore)

                          + buildRow('Flow Readiness',     flowScore)

                          + buildRow('Metadata Quality',   metaScore)

                          + buildRow('Integration Health', integScore);
 
        String overallFmt = overallScore.setScale(1).toPlainString();

        String orgDisplay = orgName != null ? orgName : 'Salesforce Org';

        String todayStr   = System.today().format();
 
        return '<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8"/>'

            + '<style>'

            + '@page{size:A4 portrait;margin:18mm}'

            + 'body{font-family:Arial,Helvetica,sans-serif;color:#111827;background:#fff;margin:0;padding:0}'

            + '.hdr{background:#1a1a2e;color:#fff;padding:28px 32px;text-align:center}'

            + '.hdr h1{font-size:22px;margin:0 0 4px}'

            + '.hdr p{color:#9ca3af;font-size:12px;margin:0}'

            + '.overall{text-align:center;padding:24px 32px 16px;border-bottom:2px solid #e5e7eb}'

            + '.big{font-size:60px;font-weight:700;color:' + overallColor + ';line-height:1}'

            + '.lbl{font-size:17px;font-weight:600;color:' + overallColor + ';margin-top:4px}'

            + '.sec{padding:16px 32px}'

            + '.sec h2{font-size:14px;font-weight:700;border-left:4px solid #6366f1;padding-left:10px;margin:0 0 12px;color:#111827}'

            + 'table{width:100%;border-collapse:collapse}'

            + 'th{text-align:left;padding:6px 8px;font-size:12px;border-bottom:2px solid #6366f1;color:#374151}'

            + 'td{padding:7px 8px;border-bottom:1px solid #f3f4f6;font-size:12px;vertical-align:middle}'

            + '.reco{display:flex;align-items:flex-start;margin-bottom:8px;font-size:12px}'

            + '.dot{width:7px;height:7px;min-width:7px;background:#6366f1;border-radius:50%;margin:3px 8px 0 0}'

            + '.cp{page-break-before:always}'

            + '.chart-wrap{text-align:center;padding:32px 0}'

            + '.ftr{background:#1a1a2e;color:#9ca3af;text-align:center;padding:14px 32px;font-size:11px;margin-top:20px}'

            + 'svg{display:block;margin:0 auto}'

            + '</style></head><body>'
 
            // Page 1: Summary

            + '<div class="hdr">'

            +   '<h1>Headless 360 Org Readiness Report</h1>'

            +   '<p>' + orgDisplay + ' &bull; Scanned ' + scanDate + '</p>'

            + '</div>'

            + '<div class="overall">'

            +   '<div class="big">' + overallFmt + ' / 100</div>'

            +   '<div class="lbl">' + overallLabel + '</div>'

            + '</div>'

            + '<div class="sec">'

            +   '<h2>Category scores</h2>'

            +   '<table>'

            +     '<thead><tr>'

            +       '<th>Category</th><th>Score</th><th style="width:180px">Progress</th><th>Status</th>'

            +     '</tr></thead>'

            +     '<tbody>' + scoreRows + '</tbody>'

            +   '</table>'

            + '</div>'

            + '<div class="sec">'

            +   '<h2>Key recommendations</h2>'

            +   reco('Replace Screen Flows with AutoLaunched Flows for agent invocability')

            +   reco('Use Named Credentials for all external HTTP callouts')

            +   reco('Add Javadoc descriptions to Apex classes and @InvocableMethod annotations')

            +   reco('Add field descriptions and help text to custom objects for agent reasoning')

            +   reco('Create a dedicated Agentforce permission set with minimum required access')

            + '</div>'

            + '<div class="ftr">'

            +   '<p>Generated by Headless 360 Readiness Scanner &bull; ' + todayStr + '</p>'

            + '</div>'
 
            // Page 2: Radar chart — svgChart injected directly as HTML markup

            + '<div class="cp sec">'

            +   '<h2>Readiness radar</h2>'

            +   '<div class="chart-wrap">'

            +   svgChart

            +   '</div>'

            + '</div>'
 
            // Page 3: Findings

            + '<div class="cp sec">'

            +   '<h2>Detailed findings</h2>'

            +   '<p style="font-size:12px;color:#6b7280">'

            +   'Export findings from the Findings tab in the scanner dashboard '

            +   'for a complete remediation breakdown by category, priority and phase.'

            +   '</p>'

            + '</div>'
 
            + '</body></html>';

    }
 
    // ─── HTML helpers ─────────────────────────────────────────────────────────
 
    private static String buildRow(String rowLabel, Decimal rowScore) {

        String  rowColor  = scoreHex(rowScore);

        String  rowFmt    = fmtScore(rowScore);

        Integer rowInt    = rowScore.intValue();

        String  rowStatus = rowScore >= 75 ? 'Healthy' : rowScore >= 50 ? 'Needs Work' : 'Critical';
 
        return '<tr>'

            + '<td style="font-weight:600;color:#374151">' + rowLabel + '</td>'

            + '<td style="font-weight:700;color:' + rowColor + ';text-align:center">' + rowFmt + '</td>'

            + '<td><div style="height:10px;background:#f3f4f6;border-radius:5px;overflow:hidden">'

            +   '<div style="height:100%;width:' + rowInt + '%;background:' + rowColor + ';border-radius:5px"></div>'

            + '</div></td>'

            + '<td style="color:' + rowColor + ';font-weight:600;text-align:center">' + rowStatus + '</td>'

            + '</tr>';

    }
 
    private static String reco(String recoText) {

        return '<div class="reco"><div class="dot"></div><span>' + recoText + '</span></div>';

    }
 
    // ─── Score helpers ────────────────────────────────────────────────────────
 
    private static String scoreHex(Decimal scoreVal) {

        Integer scoreInt = scoreVal != null ? scoreVal.intValue() : 0;

        if (scoreInt >= 75) {

            return '#22c55e';

        } else if (scoreInt >= 50) {

            return '#f59e0b';

        } else {

            return '#ef4444';

        }

    }
 
    private static String fmtScore(Decimal scoreVal) {

        if (scoreVal == null) {

            return '0';

        }

        return scoreVal.setScale(1).toPlainString();

    }

}