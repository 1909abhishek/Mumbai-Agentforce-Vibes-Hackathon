public without sharing class FetchBookingAppointmentsController {
    public class AppointmentRequest {
        @InvocableVariable(required=true)
        public String patientName;

        @InvocableVariable(required=true)
        public String mobileNumber;
    }

    public class AppointmentResponse {
        @InvocableVariable
        public String bookingStatus;

        @InvocableVariable
        public String appointmentDetails;

        @InvocableVariable
        public Integer appointmentCount;

        @InvocableVariable
        public String accountId;
    }

    private class LookupCache {
        public Map<String, Account> accountByKey = new Map<String, Account>();
        public Map<Id, List<ServiceAppointment>> appointmentsByAccountId = new Map<Id, List<ServiceAppointment>>();
        public Map<Id, List<ServiceAppointment>> appointmentsByContactId = new Map<Id, List<ServiceAppointment>>();
    }

    @InvocableMethod(label='Fetch Booked Appointments' description='Fetches booked appointment details using patient name and mobile number')
    public static List<AppointmentResponse> fetchBookedAppointments(List<AppointmentRequest> requests) {
        List<AppointmentResponse> responses = new List<AppointmentResponse>();

        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        LookupCache cache = prepareLookupCache(requests);

        for (AppointmentRequest request : requests) {
            responses.add(buildResponse(request, cache));
        }

        return responses;
    }

    private static LookupCache prepareLookupCache(List<AppointmentRequest> requests) {
        LookupCache cache = new LookupCache();
        Set<String> firstNames = collectFirstNames(requests);

        if (firstNames.isEmpty()) {
            return cache;
        }

        List<Account> matchingAccounts = [
            SELECT Id, Name, FirstName, LastName, PersonMobilePhone, PersonContactId
            FROM Account
            WHERE IsPersonAccount = true
            AND FirstName IN :firstNames
        ];

        cacheAccounts(cache, matchingAccounts);
        cacheAppointments(cache);

        return cache;
    }

    private static Set<String> collectFirstNames(List<AppointmentRequest> requests) {
        Set<String> firstNames = new Set<String>();

        for (AppointmentRequest request : requests) {
            if (!String.isBlank(request.patientName) && !String.isBlank(request.mobileNumber)) {
                firstNames.add(extractFirstName(request.patientName));
            }
        }

        return firstNames;
    }

    private static void cacheAccounts(LookupCache cache, List<Account> matchingAccounts) {
        for (Account accountRecord : matchingAccounts) {
            String accountKey = buildPatientKey(accountRecord.FirstName, accountRecord.LastName, accountRecord.PersonMobilePhone);
            cache.accountByKey.put(accountKey, accountRecord);
        }
    }

    private static void cacheAppointments(LookupCache cache) {
        Set<Id> accountIds = new Set<Id>();
        Set<Id> contactIds = new Set<Id>();

        for (Account accountRecord : cache.accountByKey.values()) {
            accountIds.add(accountRecord.Id);
            if (accountRecord.PersonContactId != null) {
                contactIds.add(accountRecord.PersonContactId);
            }
        }

        if (accountIds.isEmpty() && contactIds.isEmpty()) {
            return;
        }

        for (ServiceAppointment appointment : [
            SELECT Id, AppointmentNumber, Status, Subject, SchedStartTime, SchedEndTime,
                   ContactId, ParentRecordId, Description,
                   Healthcare_Provider__r.Name, Healthcare_Facility__r.Name,
                   Appointment_Slot__r.Name, Appointment_Slot__r.Appointment_Date__c,
                   Appointment_Slot__r.Start_Time__c, Appointment_Slot__r.End_Time__c
            FROM ServiceAppointment
            WHERE Status = 'Scheduled' AND
                (ParentRecordId IN :accountIds
               OR ContactId IN :contactIds)
            ORDER BY SchedStartTime DESC
        ]) {
            addAppointment(cache.appointmentsByAccountId, appointment.ParentRecordId, appointment);
            addAppointment(cache.appointmentsByContactId, appointment.ContactId, appointment);
        }
    }

    private static void addAppointment(Map<Id, List<ServiceAppointment>> targetMap, Id key, ServiceAppointment appointment) {
        if (key == null) {
            return;
        }

        if (!targetMap.containsKey(key)) {
            targetMap.put(key, new List<ServiceAppointment>());
        }

        targetMap.get(key).add(appointment);
    }

    private static AppointmentResponse buildResponse(AppointmentRequest request, LookupCache cache) {
        AppointmentResponse response = new AppointmentResponse();

        if (String.isBlank(request.patientName) || String.isBlank(request.mobileNumber)) {
            response.bookingStatus = 'FAILED';
            response.appointmentDetails = 'Patient name and mobile number are required.';
            response.appointmentCount = 0;
            return response;
        }

        Account patientAccount = cache.accountByKey.get(
            buildPatientKey(extractFirstName(request.patientName), extractLastName(request.patientName), request.mobileNumber)
        );

        if (patientAccount == null) {
            response.bookingStatus = 'NOT_FOUND';
            response.appointmentDetails = 'No patient account found for the provided name and mobile number.';
            response.appointmentCount = 0;
            return response;
        }

        response.accountId = patientAccount.Id;

        List<ServiceAppointment> appointments = new List<ServiceAppointment>();
        if (cache.appointmentsByAccountId.containsKey(patientAccount.Id)) {
            appointments.addAll(cache.appointmentsByAccountId.get(patientAccount.Id));
        }
        if (patientAccount.PersonContactId != null && cache.appointmentsByContactId.containsKey(patientAccount.PersonContactId)) {
            for (ServiceAppointment appointment : cache.appointmentsByContactId.get(patientAccount.PersonContactId)) {
                if (!appointments.contains(appointment)) {
                    appointments.add(appointment);
                }
            }
        }

        if (appointments.isEmpty()) {
            response.bookingStatus = 'NOT_FOUND';
            response.appointmentDetails = 'No booked appointments found for ' + request.patientName + '.';
            response.appointmentCount = 0;
            return response;
        }

        response.bookingStatus = 'SUCCESS';
        response.appointmentCount = appointments.size();
        response.appointmentDetails = buildAppointmentSummary(request.patientName, appointments);
        return response;
    }

    private static String buildAppointmentSummary(String patientName, List<ServiceAppointment> appointments) {
        List<String> appointmentLines = new List<String>();
        Integer counter = 1;

        for (ServiceAppointment appointment : appointments) {
            appointmentLines.add(
                'Appointment ' + counter + ':\n' +
                'Appointment ID: ' + valueOrDefault(appointment.AppointmentNumber, appointment.Id) + '\n' +
                'Status: ' + valueOrDefault(appointment.Status, 'Not Available') + '\n' +
                'Doctor: ' + valueOrDefault(getProviderName(appointment), 'Not Available') + '\n' +
                'Hospital: ' + valueOrDefault(getFacilityName(appointment), 'Not Available') + '\n' +
                'Date: ' + getAppointmentDate(appointment) + '\n' +
                'Time: ' + getAppointmentTime(appointment) + '\n' +
                'Slot: ' + valueOrDefault(getSlotName(appointment), 'Not Available') + '\n' +
                'Subject: ' + valueOrDefault(appointment.Subject, 'Not Available')
            );
            counter++;
        }

        return 'Booked appointments for ' + patientName + ':\n\n' + String.join(appointmentLines, '\n\n');
    }

    private static String getProviderName(ServiceAppointment appointment) {
        return appointment.Healthcare_Provider__r == null ? null : appointment.Healthcare_Provider__r.Name;
    }

    private static String getFacilityName(ServiceAppointment appointment) {
        return appointment.Healthcare_Facility__r == null ? null : appointment.Healthcare_Facility__r.Name;
    }

    private static String getSlotName(ServiceAppointment appointment) {
        return appointment.Appointment_Slot__r == null ? null : appointment.Appointment_Slot__r.Name;
    }

    private static String getAppointmentDate(ServiceAppointment appointment) {
        if (appointment.Appointment_Slot__r != null && appointment.Appointment_Slot__r.Appointment_Date__c != null) {
            return appointment.Appointment_Slot__r.Appointment_Date__c.format();
        }
        return appointment.SchedStartTime == null ? 'Not Available' : appointment.SchedStartTime.format('dd/MM/yyyy');
    }

    private static String getAppointmentTime(ServiceAppointment appointment) {
        if (appointment.Appointment_Slot__r != null && appointment.Appointment_Slot__r.Start_Time__c != null && appointment.Appointment_Slot__r.End_Time__c != null) {
            return formatTime(appointment.Appointment_Slot__r.Start_Time__c) + ' - ' + formatTime(appointment.Appointment_Slot__r.End_Time__c);
        }

        if (appointment.SchedStartTime != null && appointment.SchedEndTime != null) {
            return appointment.SchedStartTime.format('hh:mm a') + ' - ' + appointment.SchedEndTime.format('hh:mm a');
        }

        return 'Not Available';
    }

    private static String buildPatientKey(String firstName, String lastName, String mobileNumber) {
        return normalizeText(firstName) + '|' + normalizeText(lastName) + '|' + normalizePhone(mobileNumber);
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

    private static String normalizeText(String value) {
        return String.isBlank(value) ? '' : value.trim().toLowerCase();
    }

    private static String normalizePhone(String phone) {
        return String.isBlank(phone) ? '' : phone.replaceAll('[^0-9]', '');
    }

    private static String valueOrDefault(String value, String fallbackValue) {
        return String.isBlank(value) ? fallbackValue : value;
    }

    private static String formatTime(Time timeValue) {
        if (timeValue == null) {
            return '';
        }

        Integer hour = timeValue.hour();
        Integer minute = timeValue.minute();
        String amPm = hour >= 12 ? 'PM' : 'AM';
        hour = hour > 12 ? hour - 12 : (hour == 0 ? 12 : hour);
        return hour + ':' + (minute < 10 ? '0' : '') + minute + ' ' + amPm;
    }
}