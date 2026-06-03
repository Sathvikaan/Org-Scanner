import { LightningElement, api, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getScanStatus from '@salesforce/apex/H360_ScanOrchestrator.getScanStatus';
import getLatestScan from '@salesforce/apex/H360_ScanOrchestrator.getLatestScan';
import generatePdfReport
from '@salesforce/apex/H360_PdfService.generatePdfReport';
 
// ─── Chart constants ──────────────────────────────────────────────────────────
// Responsive chart sizing
const BASE_SIZE = 420;
 
// UPDATED → ONLY 4 CATEGORIES
const CATS    = ['Apex', 'Flow', 'Metadata', 'Integration'];
 
// UPDATED → 4 AXES
const ANGLES  =
    [0,1,2,3].map(
        i => -Math.PI / 2 + i * (2 * Math.PI / 4)
    );
 
// ─── Pure helpers ─────────────────────────────────────────────────────────────
function colour(s) {
    return s >= 75
        ? '#22c55e'
        : s >= 50
            ? '#f59e0b'
            : '#ef4444';
}
 
function status(s) {
    return s >= 75
        ? 'Healthy'
        : s >= 50
            ? 'Needs Work'
            : 'Critical';
}
 
function clamp(v) {
    return Math.min(
        100,
        Math.max(0, Number(v) || 0)
    );
}
 
export default class H360ReportViewer
extends LightningElement {
 
    @api recordId;
 
    @track isLoading    = true;
    @track scanRecord   = null;
    @track errorMessage = null;
    @track showChart    = false;
    @track isGenerating = false;
 
 
    // ──────────────────────────────────────────────────────────────────────────
    // LIFECYCLE
    // ──────────────────────────────────────────────────────────────────────────
 
    connectedCallback() {
        this.loadScanData();
    }
 
    
 
    // ──────────────────────────────────────────────────────────────────────────
    // LOAD DATA
    // ──────────────────────────────────────────────────────────────────────────
 
    async loadScanData() {
 
        this.isLoading = true;
 
        try {
 
            if (this.recordId) {
 
                this.scanRecord =
                    await getScanStatus({
                        scanResultId: this.recordId
                    });
 
            } else {
 
                this.scanRecord =
                    await getLatestScan();
            }
 
        } catch (e) {
 
            this.errorMessage =
                e.body
                    ? e.body.message
                    : (
                        e.message
                        || 'Load failed'
                    );
 
        } finally {
 
            this.isLoading = false;
        }
    }
 
    // ──────────────────────────────────────────────────────────────────────────
    // BUTTON CLICK
    // ──────────────────────────────────────────────────────────────────────────
 
async handleViewChartAndPdf() {
 
    try {
 
        if (!this.scanRecord) {
            this._toast('No Data', 'No scan results found.', 'warning');
            return;
        }
 
        this.isGenerating = true;
 
        // Show chart on UI
        this.showChart = true;
 
        await new Promise((resolve) => {
            requestAnimationFrame(() => setTimeout(resolve, 300));
        });
 
        // Draw chart on UI
        this.generateSvgChart();
 
        // Chart is now built server-side in Apex using <path> elements
        // that Blob.toPdf() can render — no chartImage parameter needed
        const fileUrl = await generatePdfReport({
            scanResultId: this.scanRecord.Id
        });
 
        window.open(fileUrl, '_blank');
 
    } catch (e) {
        console.error(e);
        this._toast(
            'Error',
            e.body ? e.body.message : e.message,
            'error'
        );
    } finally {
        this.isGenerating = false;
    }
}
generateSvgChart() {
 
    const scores = this.scores;
 
    // CENTER
    const center = 170;
 
    // SMALLER CHART
    const radius = 92;
 
    const angles = [
        -90,
        0,
        90,
        180
    ];
 
    let points = '';
 
    for (let i = 0; i < scores.length; i++) {
 
        const angle =
            angles[i] * Math.PI / 180;
 
        const scoreRadius =
            (scores[i] / 100) * radius;
 
        const x =
            center +
            scoreRadius * Math.cos(angle);
 
        const y =
            center +
            scoreRadius * Math.sin(angle);
 
        points += `${x},${y} `;
    }
 
    const svg = `
<svg
        xmlns="http://www.w3.org/2000/svg"
        width="340"
        height="340"
        viewBox="0 0 340 340">
 
        <!-- BACKGROUND -->
<rect
            width="340"
            height="340"
            fill="#ffffff"/>
 
        <!-- OUTER -->
<polygon
            points="170,75 265,170 170,265 75,170"
            fill="none"
            stroke="#cbd5e1"
            stroke-width="3"/>
 
        <!-- 75 -->
<polygon
            points="170,98 242,170 170,242 98,170"
            fill="none"
            stroke="#dbe4f0"
            stroke-width="2"/>
 
        <!-- 50 -->
<polygon
            points="170,122 218,170 170,218 122,170"
            fill="none"
            stroke="#e2e8f0"
            stroke-width="2"/>
 
        <!-- 25 -->
<polygon
            points="170,146 194,170 170,194 146,170"
            fill="none"
            stroke="#eef2f7"
            stroke-width="2"/>
 
        <!-- AXIS -->
<line
            x1="170"
            y1="170"
            x2="170"
            y2="75"
            stroke="#94a3b8"
            stroke-width="2"/>
 
        <line
            x1="170"
            y1="170"
            x2="265"
            y2="170"
            stroke="#94a3b8"
            stroke-width="2"/>
 
        <line
            x1="170"
            y1="170"
            x2="170"
            y2="265"
            stroke="#94a3b8"
            stroke-width="2"/>
 
        <line
            x1="170"
            y1="170"
            x2="75"
            y2="170"
            stroke="#94a3b8"
            stroke-width="2"/>
 
        <!-- SCALE -->
<text
            x="178"
            y="148"
            font-size="9"
            fill="#64748b">
            25
</text>
 
        <text
            x="178"
            y="124"
            font-size="9"
            fill="#64748b">
            50
</text>
 
        <text
            x="178"
            y="100"
            font-size="9"
            fill="#64748b">
            75
</text>
 
        <text
            x="178"
            y="78"
            font-size="9"
            fill="#64748b">
            100
</text>
 
        <!-- DATA -->
<polygon
            points="${points}"
            fill="#6366f1"
            fill-opacity="0.15"
            stroke="#4f46e5"
            stroke-width="2"/>
 
        <!-- DOTS -->
        ${this.buildDots(scores, center, radius)}
 
        <!-- APEX -->
<text
            x="170"
            y="48"
            text-anchor="middle"
            font-size="15"
            font-weight="bold"
            fill="#111827">
            Apex
</text>
 
        <text
            x="170"
            y="66"
            text-anchor="middle"
            font-size="13"
            font-weight="bold"
            fill="#4f46e5">
            ${scores[0]}/100
</text>
 
        <!-- FLOW -->
<text
            x="270"
            y="164"
            font-size="15"
            font-weight="bold"
            fill="#111827">
            Flow
</text>
 
        <text
            x="270"
            y="182"
            font-size="13"
            font-weight="bold"
            fill="#4f46e5">
            ${scores[1]}/100
</text>
 
        <!-- METADATA -->
<text
            x="170"
            y="300"
            text-anchor="middle"
            font-size="15"
            font-weight="bold"
            fill="#111827">
            Metadata
</text>
 
        <text
            x="170"
            y="318"
            text-anchor="middle"
            font-size="13"
            font-weight="bold"
            fill="#4f46e5">
            ${scores[2]}/100
</text>
 
        <!-- INTEGRATION -->
<text
            x="1"
            y="164"
            font-size="15"
            font-weight="bold"
            fill="#111827">
            Integration
</text>
 
        <text
            x="8"
            y="182"
            font-size="13"
            font-weight="bold"
            fill="#4f46e5">
            ${scores[3]}/100
</text>
 
    </svg>
    `;
 
    this.svgMarkup = svg;
 
    const container =
        this.template.querySelector(
            '.svg-container'
        );
 
    if (container) {
 
        container.innerHTML = svg;
    }
}
buildDots(scores, center, radius) {
 
    const angles = [
        -90,
        0,
        90,
        180
    ];
 
    let dots = '';
 
    for (let i = 0; i < scores.length; i++) {
 
        const angle =
            angles[i] * Math.PI / 180;
 
        const scoreRadius =
            (scores[i] / 100) * radius;
 
        const x =
            center +
            scoreRadius * Math.cos(angle);
 
        const y =
            center +
            scoreRadius * Math.sin(angle);
 
        dots += `
<circle
            cx="${x}"
            cy="${y}"
            r="8"
            fill="#4f46e5"
            stroke="#ffffff"
            stroke-width="3"/>
        `;
    }
 
    return dots;
}
async convertSvgToPng() {
 
    try {
 
        const svgElement =
            this.template.querySelector(
                '.svg-container svg'
            );
 
        if (!svgElement) {
 
            return null;
        }
 
        // -----------------------------------------
        // SVG STRING
        // -----------------------------------------
        const svgData =
            new XMLSerializer()
                .serializeToString(
                    svgElement
                );
 
        // -----------------------------------------
        // BASE64 SVG
        // -----------------------------------------
        const svgBase64 =
            btoa(
                unescape(
                    encodeURIComponent(
                        svgData
                    )
                )
            );
 
        const img =
            new Image();
 
        return await new Promise(
            (resolve, reject) => {
 
                img.onload = () => {
 
                    try {
 
                        const canvas =
                            document.createElement(
                                'canvas'
                            );
 
                        canvas.width = 340;
                        canvas.height = 340;
 
                        const ctx =
                            canvas.getContext(
                                '2d'
                            );
 
                        // White background
                        ctx.fillStyle =
                            '#ffffff';
 
                        ctx.fillRect(
    0,
    0,
    340,
    340
);
 
ctx.drawImage(
    img,
    0,
    0,
    340,
    340
);
 
                        // PNG
                        const pngData =
                            canvas.toDataURL(
                                'image/png'
                            );
 
                        resolve(
                            pngData
                        );
 
                    } catch (e) {
 
                        reject(e);
                    }
                };
 
                img.onerror = reject;
 
                img.src =
                    'data:image/svg+xml;base64,'
                    + svgBase64;
            }
        );
 
    } catch (e) {
 
        console.error(e);
 
        return null;
    }
}
    // ──────────────────────────────────────────────────────────────────────────
    // DRAW RADAR CHART
    // ──────────────────────────────────────────────────────────────────────────
 
    
 
    // ──────────────────────────────────────────────────────────────────────────
    // PDF
    // ──────────────────────────────────────────────────────────────────────────
 
    
 
    // ──────────────────────────────────────────────────────────────────────────
    // GETTERS
    // ──────────────────────────────────────────────────────────────────────────
 
    get hasData() {
        return (
            !this.isLoading
&& !!this.scanRecord
        );
    }
 
    get hasNoData() {
        return (
            !this.isLoading
&& !this.scanRecord
&& !this.errorMessage
        );
    }
 
    // UPDATED → ONLY 4 SCORES
    get scores() {
 
        if (!this.scanRecord) {
            return [0, 0, 0, 0];
        }
 
        const r = this.scanRecord;
 
        return [
            clamp(r.Apex_Score__c),
            clamp(r.Flow_Score__c),
            clamp(r.Metadata_Score__c),
            clamp(r.Integration_Score__c)
        ];
    }
 
    get overallScore() {
        return clamp(
            this.scanRecord?.Overall_Score__c
        );
    }
 
    get overallStyle() {
        return `
            color:${colour(this.overallScore)};
            font-weight:700
        `;
    }
 
    get scoreLabel() {
 
        const s =
            this.overallScore;
 
        if (s >= 75) {
            return '🟢 Headless Ready';
        }
 
        if (s >= 50) {
            return '🟡 Needs Work';
        }
 
        return '🔴 Significant Work Required';
    }
 
    get scanDate() {
 
        if (!this.scanRecord?.Scan_Date__c) {
            return '';
        }
 
        return new Date(
            this.scanRecord.Scan_Date__c
        ).toLocaleDateString(
            'en-US',
            {
                year : 'numeric',
                month: 'long',
                day  : 'numeric'
            }
        );
    }
 
    get orgName() {
        return (
            this.scanRecord?.Org_Name__c
            || 'Salesforce Org'
        );
    }
 
    // UPDATED → ONLY 4 LEGEND ITEMS
    get legendItems() {
 
        const names = [
            'Apex',
            'Flow',
            'Metadata',
            'Integration'
        ];
 
        return this.scores.map((s, i) => ({
 
            id: 'leg' + i,
 
            name: names[i],
 
            score: s,
 
            colorStyle:
                `color:${colour(s)};
                 font-weight:700`,
 
            statusLabel:
                status(s),
 
            barStyle:
                `width:${s}%;
                 background:${colour(s)}`
        }));
    }
 
    // ──────────────────────────────────────────────────────────────────────────
    // TOAST
    // ──────────────────────────────────────────────────────────────────────────
 
    _toast(
        title,
        message,
        variant
    ) {
 
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }
}