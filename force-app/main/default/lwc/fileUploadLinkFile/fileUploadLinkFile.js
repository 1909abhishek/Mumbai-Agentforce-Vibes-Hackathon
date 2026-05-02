import { LightningElement, track, api } from 'lwc';
import uploadClaimsFileToSF from '@salesforce/apex/MultiDocUploadController.uploadFile';

export default class FileUploadLinkFile extends LightningElement {
    @track uploadSuccess = false;
    @track contentDocumentId;
    @track accountId;
    @track patientName;
    @track mobileNumber;
    @track filesData = [];
    @track isSubmitDisabled = false;

    errorMessage;

    @api params = [];

    get filesDataEmpty() {
        return !this.filesData || this.filesData.length === 0;
    }

    connectedCallback() {
        this.params.forEach(param => {
            if (param.paramType === 'accountid') {
                this.accountId = param.paramValue;
            }
            if (param.paramType === 'patientname') {
                this.patientName = param.paramValue;
            }
            if (param.paramType === 'mobilenumber') {
                this.mobileNumber = param.paramValue;
            }
        });
    }

    handleAttachClick() {
        this.template
            .querySelector('.hidden-file-input')
            .click();
    }

    openfileUpload(event) {
        const files = event.target.files;

        if (!files || files.length === 0) {
            this.errorMessage = 'No files selected';
            return;
        }

        this.filesData = [];
        this.isSubmitDisabled = true;
        this.errorMessage = null;

        let loadedCount = 0;

        Array.from(files).forEach(file => {
            const reader = new FileReader();

            reader.onload = () => {
                try {
                    const base64Data = reader.result.split(',')[1];
                    
                    // Validate base64 data exists
                    if (!base64Data) {
                        this.errorMessage = `Failed to read file: ${file.name}`;
                        return;
                    }

                    this.filesData.push({
                        fileName: file.name,
                        base64Data: base64Data,
                        contentType: file.type || 'application/octet-stream'
                    });

                    loadedCount++;

                    if (loadedCount === files.length) {
                        this.isSubmitDisabled = false;
                    }
                } catch (error) {
                    this.errorMessage = `Error processing file ${file.name}: ${error.message}`;
                    this.isSubmitDisabled = false;
                }
            };

            reader.onerror = () => {
                this.errorMessage = `Error reading file: ${file.name}`;
                this.isSubmitDisabled = false;
            };

            reader.readAsDataURL(file);
        });
    }

    createCaseRecord() {
        if (!this.filesData.length) {
            this.errorMessage = 'Please upload at least one file';
            return;
        }

        this.isSubmitDisabled = true;

        try {
            const filesJson = JSON.stringify(this.filesData);
            console.log('Prepared files data for upload:', filesJson);
            console.log('Account ID:', this.accountId);
            console.log('Patient Name:', this.patientName);
            console.log('Mobile Number:', this.mobileNumber);

            uploadClaimsFileToSF({
                filesJson: filesJson,
                accountId: this.accountId,
                patientName: this.patientName,
                mobileNumber: this.mobileNumber 
            })
            .then(result => {
                this.contentDocumentId = result;
                this.uploadSuccess = true;
                this.filesData = [];
                this.errorMessage = null;
                this.isSubmitDisabled = false;
            })
            .catch(error => {
                console.error('Upload error:', error);
                this.errorMessage = error?.body?.message || 'File upload failed';
                this.uploadSuccess = false;
                this.isSubmitDisabled = false;
            });
        } catch (error) {
            this.errorMessage = `Error preparing upload: ${error.message}`;
            this.isSubmitDisabled = false;
        }
    }
}