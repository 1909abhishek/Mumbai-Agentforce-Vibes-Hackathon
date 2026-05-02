import { LightningElement } from 'lwc';
import heroImage from '@salesforce/resourceUrl/OncoGlobal_Hero';
import aboutImage from '@salesforce/resourceUrl/OncoGlobal_About';
import oncologyImage from '@salesforce/resourceUrl/OncoGlobal_Oncology';
import radiationImage from '@salesforce/resourceUrl/OncoGlobal_Radiation';
import surgeryImage from '@salesforce/resourceUrl/OncoGlobal_Surgery';
import diagnosticsImage from '@salesforce/resourceUrl/OncoGlobal_Diagnostics';
import supportImage from '@salesforce/resourceUrl/OncoGlobal_Support';
import researchImage from '@salesforce/resourceUrl/OncoGlobal_Research';
import californiaImage from '@salesforce/resourceUrl/OncoGlobal_California';
import newyorkImage from '@salesforce/resourceUrl/OncoGlobal_NewYork';
import texasImage from '@salesforce/resourceUrl/OncoGlobal_Texas';
import floridaImage from '@salesforce/resourceUrl/OncoGlobal_Florida';

export default class Onco_homePage extends LightningElement {
    // Static resource URLs
    heroImageUrl = heroImage;
    aboutImageUrl = aboutImage;
    oncologyImageUrl = oncologyImage;
    radiationImageUrl = radiationImage;
    surgeryImageUrl = surgeryImage;
    diagnosticsImageUrl = diagnosticsImage;
    supportImageUrl = supportImage;
    researchImageUrl = researchImage;
    californiaImageUrl = californiaImage;
    newyorkImageUrl = newyorkImage;
    texasImageUrl = texasImage;
    floridaImageUrl = floridaImage;

    // Component properties for dynamic content
    get currentYear() {
        return new Date().getFullYear();
    }

    // Navigation methods
    handleVisitWebsite() {
        window.open('https://oncoglobal.com', '_blank');
    }

    handleLearnMore() {
        window.open('https://oncoglobal.com/about', '_blank');
    }

    handleFindLocation() {
        window.open('https://oncoglobal.com/locations', '_blank');
    }
}