public without sharing class AppointmentBookingController {
    // Inner class for booking request
    public class BookingRequest {
        @InvocableVariable(required=true)
        public String patientName;
        @InvocableVariable(required=true)
        public String mobileNumber;
        @InvocableVariable(required=true)
        public String emailId;
        @InvocableVariable(required=true)
        public String doctorName;
        @InvocableVariable(required=true)
        public String facilityName;
        @InvocableVariable(required=true)
        public String slotName;
        @InvocableVariable(required=true)
        public Date appointmentDate;
    }

    // Inner class for booking response
    public class BookingResponse {
        @InvocableVariable
        public String bookingStatus;
        @InvocableVariable
        public String appointmentDetails;
        @InvocableVariable
        public String appointmentId;
        @InvocableVariable
        public String accountId;
    }

    // Inner data structure for efficient bulk processing
    public class BookingDataCache {
        public Map<String, HealthcareProvider> doctorMap = new Map<String, HealthcareProvider>();
        public Map<String, HealthcareFacility> facilityMap = new Map<String, HealthcareFacility>();
        public Map<String, Appointment_Slot__c> slotMap = new Map<String, Appointment_Slot__c>();
        public Map<String, Id> existingAccounts = new Map<String, Id>();
        public Map<Id, Id> accountToContactMap = new Map<Id, Id>();
    }

    @InvocableMethod(label='Book Appointment')
    public static List<BookingResponse> bookAppointment(List<BookingRequest> requests) {
        List<BookingResponse> results = new List<BookingResponse>();

        if (requests.isEmpty()) {
            return results;
        }

        // Prepare bulk data cache
        BookingDataCache dataCache = prepareBulkData(requests);

        // Process each booking request
        List<ServiceAppointment> appointmentsToInsert = new List<ServiceAppointment>();
        List<Appointment_Slot__c> slotsToUpdate = new List<Appointment_Slot__c>();

        for (BookingRequest request : requests) {
            BookingResponse response = processBooking(
                request,
                dataCache,
                appointmentsToInsert,
                slotsToUpdate
            );
            results.add(response);
        }

        // Execute bulk DML operations
        if (!appointmentsToInsert.isEmpty()) {
            insert appointmentsToInsert;
        }
        if (!slotsToUpdate.isEmpty()) {
            update slotsToUpdate;
        }

        // Send confirmation emails to users
        sendAppointmentConfirmationEmails(results, requests);

        return results;
    }

    // Prepare all required data in bulk
    private static BookingDataCache prepareBulkData(List<BookingRequest> requests) {
        BookingDataCache cache = new BookingDataCache();

        Set<String> doctorNames = new Set<String>();
        Set<String> facilityNames = new Set<String>();
        Set<String> slotNames = new Set<String>();
        Set<String> mobileNumbers = new Set<String>();
        Set<Date> appointmentDates = new Set<Date>();

        for (BookingRequest request : requests) {
            doctorNames.add(request.doctorName);
            facilityNames.add(request.facilityName);
            slotNames.add(request.slotName);
            if (!String.isBlank(request.mobileNumber)) {
                mobileNumbers.add(request.mobileNumber);
            }
            if (request.appointmentDate != null) {
                appointmentDates.add(request.appointmentDate);
            }
        }

        // Bulk query healthcare providers
        for (HealthcareProvider doctor : [
            SELECT Id, Name
            FROM HealthcareProvider
            WHERE Name IN :doctorNames
        ]) {
            cache.doctorMap.put(doctor.Name, doctor);
        }

        // Bulk query healthcare facilities
        for (HealthcareFacility facility : [
            SELECT Id, Name
            FROM HealthcareFacility
            WHERE Name IN :facilityNames
        ]) {
            cache.facilityMap.put(facility.Name, facility);
        }

        // Bulk query appointment slots with all required data
        for (Appointment_Slot__c slot : [
            SELECT Id, Name, Healthcare_Provider__c, Appointment_Date__c, Start_Time__c, End_Time__c, Status__c
            FROM Appointment_Slot__c
            WHERE Name IN :slotNames
            AND Appointment_Date__c IN :appointmentDates
            AND Status__c = 'Available'
        ]) {
            cache.slotMap.put(buildSlotKey(slot.Name, slot.Appointment_Date__c), slot);
        }

        // Bulk query existing patient accounts by mobile number
        for (Account acc : [
            SELECT Id, FirstName, LastName, PersonMobilePhone, PersonEmail, PersonContactId
            FROM Account
            WHERE IsPersonAccount = true
            AND PersonMobilePhone IN :mobileNumbers
        ]) {
            String key = normalizePhone(acc.PersonMobilePhone);
            cache.existingAccounts.put(key, acc.Id);
            cache.accountToContactMap.put(acc.Id, acc.PersonContactId);
        }

        return cache;
    }

    // Process individual booking with ServiceAppointment as primary
    private static BookingResponse processBooking(
        BookingRequest request,
        BookingDataCache dataCache,
        List<ServiceAppointment> appointmentsToInsert,
        List<Appointment_Slot__c> slotsToUpdate
    ) {
        BookingResponse response = new BookingResponse();

        // Step 1: Validate input
        if (!validateBookingInput(request, response)) {
            return response;
        }

        // Step 2: Validate and retrieve doctor
        HealthcareProvider doctor = dataCache.doctorMap.get(request.doctorName);
        if (doctor == null) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Doctor "' + request.doctorName + '" not found in system.';
            return response;
        }

        // Step 3: Validate and retrieve facility
        HealthcareFacility facility = dataCache.facilityMap.get(request.facilityName);
        if (facility == null) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Healthcare Facility "' + request.facilityName + '" not found.';
            return response;
        }

        // Step 4: Validate and retrieve appointment slot
        Appointment_Slot__c slot = dataCache.slotMap.get(buildSlotKey(request.slotName, request.appointmentDate));
        if (slot == null) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Appointment slot "' + request.slotName + '" is unavailable for date ' + request.appointmentDate;
            return response;
        }

        if (slot.Healthcare_Provider__c != doctor.Id) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Selected slot does not belong to Dr. ' + request.doctorName + '.';
            return response;
        }

        if (slot.Appointment_Date__c != request.appointmentDate) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Selected slot does not match the requested appointment date.';
            return response;
        }

        // Step 5: Handle patient account (create if not exists)
        String accountKey = normalizePhone(request.mobileNumber);
        Id accountId = dataCache.existingAccounts.get(accountKey);

        if (accountId == null) {
            accountId = createPatientAccount(request);
            if (accountId == null) {
                response.bookingStatus = 'FAILED';
                response.appointmentDetails = 'Failed to create or retrieve patient account.';
                return response;
            }

            // Cache for subsequent requests in same transaction
            dataCache.existingAccounts.put(accountKey, accountId);
        } else if (String.isNotBlank(request.emailId)) {
            // Keep Person Account email in sync when reusing existing account
            update new Account(
                Id = accountId,
                PersonEmail = request.emailId.trim()
            );
        }

        Id contactId = dataCache.accountToContactMap.get(accountId);
        if (contactId == null) {
            List<Account> accountRows = [
                SELECT Id, PersonContactId
                FROM Account
                WHERE Id = :accountId
                LIMIT 1
            ];
            if (!accountRows.isEmpty()) {
                contactId = accountRows[0].PersonContactId;
                dataCache.accountToContactMap.put(accountId, contactId);
            }
        }

        if (contactId == null) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Failed to resolve patient contact for appointment.';
            return response;
        }

        // Step 6: Create ServiceAppointment record
        ServiceAppointment serviceAppt = buildServiceAppointment(request, doctor, facility, slot, accountId, contactId);
        appointmentsToInsert.add(serviceAppt);

        // Step 7: Mark slot as booked
        slot.Status__c = 'Booked';
        slotsToUpdate.add(slot);

        // Step 8: Build success response
        buildSuccessResponse(response, request, doctor, facility, slot, accountId, serviceAppt);

        return response;
    }

    // Build ServiceAppointment with all necessary fields
    private static ServiceAppointment buildServiceAppointment(
        BookingRequest request,
        HealthcareProvider doctor,
        HealthcareFacility facility,
        Appointment_Slot__c slot,
        Id accountId,
        Id contactId
    ) {
        ServiceAppointment appt = new ServiceAppointment();

        // Link to patient
        appt.ContactId = contactId;
        appt.ParentRecordId = accountId;

        // Link to healthcare provider and facility (custom fields)
        appt.Healthcare_Provider__c = doctor.Id;
        appt.Healthcare_Facility__c = facility.Id;

        // Link to appointment slot
        appt.Appointment_Slot__c = slot.Id;

        // Standard ServiceAppointment fields
        appt.Subject = 'Medical Appointment with Dr. ' + doctor.Name;
        appt.Description = buildAppointmentDescription(doctor, facility, slot);
        appt.Status = 'Scheduled';

        // Set appointment timing from slot
        Datetime startDateTime = Datetime.newInstance(slot.Appointment_Date__c, slot.Start_Time__c);
        Datetime endDateTime = Datetime.newInstance(slot.Appointment_Date__c, slot.End_Time__c);

        appt.SchedStartTime = startDateTime;
        appt.SchedEndTime = endDateTime;

        // Calculate duration in minutes
        Long durationMinutes = (endDateTime.getTime() - startDateTime.getTime()) / 60000;
        appt.Duration = (Integer)durationMinutes;

        // Additional appointment details
        appt.Phone = request.mobileNumber;
        appt.Email = request.emailId;
        appt.Comments = 'Booked via Agentforce Patient Agent';

        return appt;
    }

    // Build descriptive appointment details
    private static String buildAppointmentDescription(HealthcareProvider doctor, HealthcareFacility facility, Appointment_Slot__c slot) {
        return 'Medical Appointment Details:\n' +
               'Date: ' + slot.Appointment_Date__c.format() + '\n' +
               'Time: ' + formatTime(slot.Start_Time__c) + ' - ' + formatTime(slot.End_Time__c) + '\n' +
               'Healthcare Provider: Dr. ' + doctor.Name + '\n' +
               'Facility: ' + facility.Name;
    }

    // Build success response with appointment details
    private static void buildSuccessResponse(
        BookingResponse response,
        BookingRequest request,
        HealthcareProvider doctor,
        HealthcareFacility facility,
        Appointment_Slot__c slot,
        Id accountId,
        ServiceAppointment appt
    ) {
        response.bookingStatus = 'SUCCESS';
        response.accountId = accountId;
        response.appointmentId = appt.Id;

        response.appointmentDetails = 'Appointment Booked Successfully!\n\n' +
                                     '════════════════════════════════════\n' +
                                     'APPOINTMENT CONFIRMATION\n' +
                                     '════════════════════════════════════\n\n' +
                                     'Patient Name: ' + request.patientName + '\n' +
                                     'Mobile: ' + request.mobileNumber + '\n' +
                                     'Email: ' + request.emailId + '\n\n' +
                                     'Healthcare Provider: Dr. ' + doctor.Name + '\n' +
                                     'Facility: ' + facility.Name + '\n' +
                                     'Appointment Date: ' + slot.Appointment_Date__c.format() + '\n' +
                                     'Appointment Time: ' + formatTime(slot.Start_Time__c) + ' - ' + formatTime(slot.End_Time__c) + '\n' +
                                     'Slot ID: ' + slot.Name + '\n\n' +
                                     'Confirmation has been sent to your email.\n' +
                                     'Please arrive 10 minutes before your appointment.\n' +
                                     '════════════════════════════════════';
    }

    // Validate booking request input
    private static Boolean validateBookingInput(BookingRequest request, BookingResponse response) {
        List<String> validationErrors = new List<String>();

        if (String.isBlank(request.patientName)) {
            validationErrors.add('Patient name is required.');
        }

        if (String.isBlank(request.mobileNumber)) {
            validationErrors.add('Mobile number is required.');
        }

        if (String.isBlank(request.emailId)) {
            validationErrors.add('Email ID is required.');
        }

        if (String.isBlank(request.doctorName)) {
            validationErrors.add('Doctor name is required.');
        }

        if (String.isBlank(request.facilityName)) {
            validationErrors.add('Healthcare facility is required.');
        }

        if (String.isBlank(request.slotName)) {
            validationErrors.add('Appointment slot selection is required.');
        }

        if (request.appointmentDate == null) {
            validationErrors.add('Appointment date is required.');
        }

        if (!validationErrors.isEmpty()) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Validation Error:\n' + String.join(validationErrors, '\n');
            return false;
        }

        return true;
    }

    // Create or fetch patient account directly in Apex (no flow)
    private static Id createPatientAccount(BookingRequest request) {
        Id existingId = findExistingPersonAccountId(request);
        if (existingId != null) {
            return existingId;
        }

        return createPersonAccountDirectly(request);
    }

    // Find existing person account by normalized phone and patient name
    private static Id findExistingPersonAccountId(BookingRequest request) {
        String requestedPhoneDigits = normalizePhone(request.mobileNumber);
        String requestedFirstName = extractFirstName(request.patientName);
        String requestedLastName = extractLastName(request.patientName);

        List<Account> candidates;
        if (String.isBlank(requestedLastName)) {
            candidates = [
                SELECT Id, PersonMobilePhone
                FROM Account
                WHERE IsPersonAccount = true
                AND FirstName = :requestedFirstName
                ORDER BY CreatedDate DESC
                LIMIT 25
            ];
        } else {
            candidates = [
                SELECT Id, PersonMobilePhone
                FROM Account
                WHERE IsPersonAccount = true
                AND FirstName = :requestedFirstName
                AND LastName = :requestedLastName
                ORDER BY CreatedDate DESC
                LIMIT 25
            ];
        }

        for (Account acc : candidates) {
            if (normalizePhone(acc.PersonMobilePhone) == requestedPhoneDigits) {
                return acc.Id;
            }
        }

        return null;
    }

    // Direct creation fallback when account does not exist
    private static Id createPersonAccountDirectly(BookingRequest request) {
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
        acc.FirstName = extractFirstName(request.patientName);
        acc.LastName = String.isBlank(extractLastName(request.patientName)) ? 'Patient' : extractLastName(request.patientName);
        acc.PersonMobilePhone = request.mobileNumber;
        acc.PersonEmail = request.emailId;
        insert acc;
        return acc.Id;
    }

    // Extract first name from full name
    private static String extractFirstName(String fullName) {
        if (String.isBlank(fullName)) {
            return '';
        }

        List<String> nameParts = fullName.trim().split(' ');
        return nameParts.size() > 0 ? nameParts[0] : fullName;
    }

    // Extract last name from full name
    private static String extractLastName(String fullName) {
        if (String.isBlank(fullName)) {
            return '';
        }

        List<String> nameParts = fullName.trim().split(' ');
        if (nameParts.size() > 1) {
            List<String> lastNameParts = new List<String>();
            for (Integer i = 1; i < nameParts.size(); i++) {
                lastNameParts.add(nameParts[i]);
            }
            return String.join(lastNameParts, ' ');
        }
        return '';
    }

    // Normalize phone number for reliable matching across formats
    private static String normalizePhone(String phone) {
        if (String.isBlank(phone)) {
            return '';
        }
        return phone.replaceAll('[^0-9]', '');
    }

    private static String buildSlotKey(String slotName, Date appointmentDate) {
        return (String.isBlank(slotName) ? '' : slotName.trim().toLowerCase()) +
            '|' +
            (appointmentDate == null ? '' : String.valueOf(appointmentDate));
    }

    // Send confirmation emails to booked users
    private static void sendAppointmentConfirmationEmails(
        List<BookingResponse> responses,
        List<BookingRequest> requests
    ) {
        if (responses == null || requests == null || responses.isEmpty() || requests.isEmpty()) {
            return;
        }

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        Integer total = Math.min(responses.size(), requests.size());

        for (Integer i = 0; i < total; i++) {
            BookingResponse response = responses[i];
            BookingRequest request = requests[i];

            if (response == null || request == null) {
                continue;
            }

            if (response.bookingStatus == 'SUCCESS' && String.isNotBlank(request.emailId)) {
                Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
                email.setToAddresses(new List<String>{ request.emailId.trim() });
                email.setSubject('Appointment Booking Confirmation');
                email.setPlainTextBody(response.appointmentDetails);
                email.setHtmlBody(buildEmailBody(response.appointmentDetails));
                email.setSaveAsActivity(false);
                emails.add(email);
            }
        }

        if (!emails.isEmpty()) {
            try {
                Messaging.sendEmail(emails);
            } catch (Exception e) {
                System.debug('Error sending appointment confirmation emails: ' + e.getMessage());
            }
        }
    }

    // Build HTML template for confirmation email
    private static String buildEmailBody(String plainTextDetails) {
        String details = String.isBlank(plainTextDetails) ? 'Your appointment has been booked successfully.' : plainTextDetails;

        return '<html>' +
               '<head>' +
               '<style>' +
               'body { font-family: Arial, sans-serif; color: #333; margin: 0; padding: 0; }' +
               '.container { max-width: 640px; margin: 0 auto; background: #f8f9fb; border-radius: 8px; overflow: hidden; }' +
               '.header { background: #0070d2; color: #fff; padding: 18px; text-align: center; font-size: 22px; font-weight: bold; }' +
               '.content { padding: 20px; background: #fff; line-height: 1.7; }' +
               '.footer { padding: 14px 20px; font-size: 12px; color: #666; background: #f8f9fb; }' +
               '</style>' +
               '</head>' +
               '<body>' +
               '<div class="container">' +
               '<div class="header">Appointment Confirmed</div>' +
               '<div class="content">' + details.escapeHtml4().replace('\n', '<br/>') + '</div>' +
               '<div class="footer">Please arrive 10 minutes before your appointment.</div>' +
               '</div>' +
               '</body>' +
               '</html>';
    }

    // Format time to 12-hour format
    private static String formatTime(Time t) {
        if (t == null) {
            return '';
        }
        Integer hour = t.hour();
        Integer minute = t.minute();
        String amPm = hour >= 12 ? 'PM' : 'AM';
        hour = hour > 12 ? hour - 12 : (hour == 0 ? 12 : hour);
        return hour + ':' + (minute < 10 ? '0' : '') + minute + ' ' + amPm;
    }
}