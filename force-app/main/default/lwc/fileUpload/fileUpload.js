import { api,LightningElement } from 'lwc';
const AGENT = "Agent";
const ENDUSER = "EndUser";
const CHATBOT = "Chatbot";
const PARTICIPANT_TYPES = [ ENDUSER, AGENT, CHATBOT ];
const MESSAGE_CONTENT_CLASS = "embedded-messaging-message-content";

export default class FileUpload extends LightningElement {
    strMessage; 
        params = [];
        textContent;
        showCaseForm = false;
        /**
        * Deployment configuration data
        * @type {Object}
        */
        @api configuration;
    
        /**
        * Conversation entry data
        * @type {Object}
        */
        @api conversationEntry;
    
        /**
        * Returns the sender of this conversation entry
        * @returns {string}
        */
        get sender() {
    
            return this.conversationEntry.sender 
                && this.conversationEntry.sender.role;
    
        }
    
        /**
        * Returns the class name of the message bubble.
        * @returns {string}
        */
        get claimsgenerateMessageBubbleClassname() {
    
            if ( this.isSupportedSender() ) {
    
                // If the sender is an agent, end user or chatbot, return the appropriate class name
                return `${ MESSAGE_CONTENT_CLASS } ${ this.sender }`;
    
            } else {
    
                // If the sender is not supported, throw an error
                throw new Error(
                    `Unsupported participant type passed in: ${ this.sender }`
                );
    
            }
    
        }
    
        /**
        * True if the sender is a support participant type.
        * @returns {Boolean}
        */
        isSupportedSender() {
    
            return PARTICIPANT_TYPES.some(
                ( participantType ) => 
                    this.sender === participantType,
            );
    
        }
    
        /* Connected Callback */
        connectedCallback() {
    
            try {
    
                const entryPayload = 
                    JSON.parse( this.conversationEntry.entryPayload );
    
                if (
                    entryPayload.abstractMessage &&
                    entryPayload.abstractMessage.staticContent
                ) {
    
                    // Extract the text content from the entry payload
                    this.textContent = 
                        entryPayload.abstractMessage.staticContent.text;
    
                }
    
            } catch (e) {
    
                // Handle JSON parsing error
                console.error( e );
    
            }

            this.parseUploadInstruction();
    
            // Log results:
            console.log("Params:", JSON.stringify( this.params ));
            console.log( "textContent:", this.textContent);
    
        }

    parseUploadInstruction() {
        this.params = [];
        this.showCaseForm = false;

        if (!this.textContent) {
            this.textContent = '';
            return;
        }

        // 1) Preferred: JSON wrapped between $...$
        const wrappedJsonRegex = /\$([\s\S]*?)\$/;
        const wrappedMatch = this.textContent.match(wrappedJsonRegex);
        if (wrappedMatch && wrappedMatch[1]) {
            const parsedWrapped = this.tryParseJsonInstruction(wrappedMatch[1]);
            if (parsedWrapped != null) {
                this.applyParsedInstruction(parsedWrapped);
                this.textContent = this.textContent.replace(wrappedJsonRegex, '').trim();
                return;
            }
        }

        // 2) Fallback: raw JSON object present in message body
        const rawJsonRegex = /(\{[\s\S]*"type"[\s\S]*\})/;
        const rawMatch = this.textContent.match(rawJsonRegex);
        if (rawMatch && rawMatch[1]) {
            const parsedRaw = this.tryParseJsonInstruction(rawMatch[1]);
            if (parsedRaw != null) {
                this.applyParsedInstruction(parsedRaw);
                this.textContent = this.textContent.replace(rawJsonRegex, '').trim();
            }
        }
    }

    tryParseJsonInstruction(rawJson) {
        if (!rawJson) {
            return null;
        }

        // Attempt strict JSON parse first
        try {
            return JSON.parse(rawJson);
        } catch (strictError) {
            // Fallback for common bot-authoring input using single quotes
            try {
                const normalizedJson = rawJson
                    .replace(/([{,]\s*)'([^']+?)'\s*:/g, '$1"$2":')
                    .replace(/:\s*'([^']*?)'/g, ':"$1"');
                return JSON.parse(normalizedJson);
            } catch (fallbackError) {
                console.error('Error parsing upload instruction JSON:', fallbackError);
                return null;
            }
        }
    }

    applyParsedInstruction(parsedJSON) {
        this.params = parsedJSON.params || [];
        const type = parsedJSON.type ? parsedJSON.type.toLowerCase() : 'unknown';

        if (type === 'caseform') {
            this.showCaseForm = true;
        }
    }
    
        handleCaseClose( event ) {
    
            // This method is called when the case is created successfully
            this.showCaseForm = false;
            console.log( 
                'Message::',
                event.detail.message
            );
            this.strMessage = event.detail.message;
    
        }

}