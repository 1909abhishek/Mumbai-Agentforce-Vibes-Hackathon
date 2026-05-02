public without sharing class MultiDocUploadController {
   
    public class FileWrapper {
        public String fileName;
        public String base64Data;
        public String contentType;
    }

    @AuraEnabled
    public static List<String> uploadFile(
        String filesJson,
        String accountId,
        String patientName,
        String mobileNumber 
    ) {
        if (String.isBlank(filesJson)) {
            throw new AuraHandledException('No files payload received.');
        }

        // List<FileWrapper> files;
  /*      try {
            files = (List<FileWrapper>) JSON.deserialize(filesJson, List<FileWrapper>.class);
        } catch (Exception ex) {
            throw new AuraHandledException('Invalid files payload. Please retry with a smaller file.');
        }

        if (files == null || files.isEmpty()) {
            throw new AuraHandledException('No files received for upload.');
        }

        Id resolvedAccountId = resolveOrCreateAccountId(accountId, patientName, mobileNumber);
        if (resolvedAccountId == null) {
            throw new AuraHandledException('Unable to resolve or create patient account for file linking.');
        }
*/
        List<String> docIds = new List<String>();
        // System.debug('Resolved Account ID: ' + resolvedAccountId);
        System.debug('Resolved Account ID: ' + accountId);
         List<FileWrapper> files =
            (List<FileWrapper>) JSON.deserialize(filesJson, List<FileWrapper>.class);
        for (FileWrapper file : files) {
            // if (file == null || String.isBlank(file.fileName) || String.isBlank(file.base64Data)) {
            //     continue;
            // }

                // try {
                    //  Create file
                    ContentVersion cv = new ContentVersion();
                    cv.Title = file.fileName;
                    cv.PathOnClient = file.fileName;
                
                    // Validate base64 data
                    // if (String.isBlank(file.base64Data) || file.base64Data.length() < 4) {
                    //     throw new AuraHandledException('Invalid or corrupted file data for: ' + file.fileName);
                    // }
                
                    cv.VersionData = EncodingUtil.base64Decode(file.base64Data);
                    cv.IsMajorVersion = true;
                    insert cv;

                    //  Fetch ContentDocumentId 
                    cv = [
                        SELECT ContentDocumentId,Title  
                        FROM ContentVersion
                        WHERE Id = :cv.Id
                    ];

                    //  Link to Account
                    insert new ContentDocumentLink(
                        ContentDocumentId = cv.ContentDocumentId,
                        LinkedEntityId = accountId,
                        // LinkedEntityId = resolvedAccountId,
                        ShareType = 'V',
                        Visibility = 'AllUsers'
                    );

                    docIds.add(cv.ContentDocumentId);
                // } catch (Exception e) {
                //     throw new AuraHandledException('File upload error for ' + file.fileName + ': ' + e.getMessage());
                // }
           
        }
     
        return docIds;
    }

    private static Id resolveOrCreateAccountId(String accountIdInput, String patientName, String mobileNumber) {
        if (String.isNotBlank(accountIdInput)) {
            if (!isValidSalesforceId(accountIdInput)) {
                throw new AuraHandledException('Invalid account id provided.');
            }

            List<Account> existingAccount = [
                SELECT Id, PersonEmail
                FROM Account
                WHERE Id = :accountIdInput
                LIMIT 1
            ];
            if (!existingAccount.isEmpty()) {
                return existingAccount[0].Id;
            }
        }

        Id matchedAccountId = findExistingPersonAccountId(patientName, mobileNumber);
        if (matchedAccountId != null) {
            return matchedAccountId;
        }

        return createPersonAccount(patientName, mobileNumber);
    }

    private static Id findExistingPersonAccountId(String patientName, String mobileNumber) {
        if (String.isBlank(patientName) || String.isBlank(mobileNumber)) {
            return null;
        }

        String firstName = extractFirstName(patientName);
        String lastName = extractLastName(patientName);
        String normalizedInputPhone = normalizePhone(mobileNumber);

        System.debug(firstName + ' ' + lastName + ' ' + normalizedInputPhone);

        List<Account> candidates;
        if (String.isBlank(lastName)) {
            candidates = [
                SELECT Id, PersonMobilePhone
                FROM Account
                WHERE IsPersonAccount = true
                AND FirstName = :firstName
                ORDER BY CreatedDate DESC
                LIMIT 25
            ];
        } else {
            candidates = [
                SELECT Id, PersonMobilePhone
                FROM Account
                WHERE IsPersonAccount = true
                AND FirstName = :firstName
                AND LastName = :lastName
                ORDER BY CreatedDate DESC
                LIMIT 25
            ];
        }

        for (Account acc : candidates) {
            if (normalizePhone(acc.PersonMobilePhone) == normalizedInputPhone) {
                return acc.Id;
            }
        }

        return null;
    }

    private static Id createPersonAccount(String patientName, String mobileNumber) {
        if (String.isBlank(patientName) || String.isBlank(mobileNumber)) {
            return null;
        }

        List<RecordType> personRecordTypes = [
            SELECT Id
            FROM RecordType
            WHERE SObjectType = 'Account'
            AND IsPersonType = true
            LIMIT 1
        ];

        if (personRecordTypes.isEmpty()) {
            return null;
        }

        Account acc = new Account();
        acc.RecordTypeId = personRecordTypes[0].Id;
        acc.FirstName = extractFirstName(patientName);
        acc.LastName = String.isBlank(extractLastName(patientName)) ? 'Patient' : extractLastName(patientName);
        acc.PersonMobilePhone = mobileNumber;
        insert acc;
        return acc.Id;
    }

    private static String extractFirstName(String fullName) {
        if (String.isBlank(fullName)) {
            return '';
        }
        List<String> nameParts = fullName.trim().split(' ');
        return nameParts.isEmpty() ? '' : nameParts[0];
    }

    private static String extractLastName(String fullName) {
        if (String.isBlank(fullName)) {
            return '';
        }

        List<String> nameParts = fullName.trim().split(' ');
        if (nameParts.size() <= 1) {
            return '';
        }

        List<String> lastNameParts = new List<String>();
        for (Integer i = 1; i < nameParts.size(); i++) {
            lastNameParts.add(nameParts[i]);
        }

        return String.join(lastNameParts, ' ');
    }

    private static String normalizePhone(String phone) {
        return String.isBlank(phone) ? '' : phone.replaceAll('[^0-9]', '');
    }

    private static Boolean isValidSalesforceId(String idValue) {
        if (String.isBlank(idValue)) {
            return false;
        }
        Integer len = idValue.length();
        return (len == 15 || len == 18) && Pattern.matches('^[a-zA-Z0-9]+$', idValue);
    }


}