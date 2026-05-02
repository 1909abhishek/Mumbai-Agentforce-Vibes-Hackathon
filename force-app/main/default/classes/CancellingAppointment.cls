public without sharing class CancellingAppointment {
    public class CancellationRequest {
        @InvocableVariable(required=true)
        public String patientName;

        @InvocableVariable(required=true)
        public String mobileNumber;

        @InvocableVariable(required=false)
        public String appointmentId;
    }

    public class CancellationResponse {
        @InvocableVariable
        public String status;

        @InvocableVariable
        public String message;

        @InvocableVariable
        public String appointmentDetails;

        @InvocableVariable
        public Integer appointmentCount;
    }

    @InvocableMethod(label='Cancel Appointment' description='Displays and cancels booked appointments for a patient')
    public static List<CancellationResponse> processAppointmentCancellation(List<CancellationRequest> requests) {
        List<CancellationResponse> responses = new List<CancellationResponse>();

        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        for (CancellationRequest request : requests) {
            responses.add(processRequest(request));
        }

        return responses;
    }

    private static CancellationResponse processRequest(CancellationRequest request) {
        CancellationResponse response = new CancellationResponse();

        // Validate input
        if (String.isBlank(request.patientName) || String.isBlank(request.mobileNumber)) {
            response.status = 'FAILED';
            response.message = 'Patient name and mobile number are required.';
            return response;
        }

        // Find patient account
        Account patientAccount = findPatientAccount(request.patientName, request.mobileNumber);
        if (patientAccount == null) {
            response.status = 'NOT_FOUND';
            response.message = 'No patient account found for the provided name and mobile number.';
            return response;
        }

        // Fetch all appointments for the patient
        List<ServiceAppointment> patientAppointments = fetchPatientAppointments(patientAccount.Id, patientAccount.PersonContactId);

        if (patientAppointments.isEmpty()) {
            response.status = 'NOT_FOUND';
            response.message = 'No booked appointments found for ' + request.patientName + '.';
            return response;
        }

        // If appointment number is provided, cancel it
        if (!String.isBlank(request.appointmentId)) {
            return cancelAppointment(request.appointmentId, patientAppointments, request.patientName);
        }

        // Otherwise, display all appointments for selection
        response.status = 'SELECT_APPOINTMENT';
        response.appointmentCount = patientAppointments.size();
        response.appointmentDetails = buildAppointmentList(request.patientName, patientAppointments);
        response.message = 'Please provide an Appointment Number to cancel from the list above.';

        return response;
    }

    private static Account findPatientAccount(String patientName, String mobileNumber) {
        String firstName = extractFirstName(patientName);
        String lastName = extractLastName(patientName);
        String normalizedPhone = normalizePhone(mobileNumber);

        List<Account> candidates;
        if (String.isBlank(lastName)) {
            candidates = [
                SELECT Id, Name, FirstName, LastName, PersonMobilePhone, PersonContactId
                FROM Account
                WHERE IsPersonAccount = true
                AND FirstName = :firstName
                LIMIT 25
            ];
        } else {
            candidates = [
                SELECT Id, Name, FirstName, LastName, PersonMobilePhone, PersonContactId
                FROM Account
                WHERE IsPersonAccount = true
                AND FirstName = :firstName
                AND LastName = :lastName
                LIMIT 25
            ];
        }

        for (Account acc : candidates) {
            if (normalizePhone(acc.PersonMobilePhone) == normalizedPhone) {
                return acc;
            }
        }

        return null;
    }

    private static List<ServiceAppointment> fetchPatientAppointments(Id accountId, Id contactId) {
        List<ServiceAppointment> appointments = [
            SELECT Id, AppointmentNumber, Status, Subject, SchedStartTime, SchedEndTime,
                   ContactId, ParentRecordId, Phone, Email,
                   Healthcare_Provider__r.Name, Healthcare_Facility__r.Name,
                   Appointment_Slot__r.Name, Appointment_Slot__r.Appointment_Date__c,
                   Appointment_Slot__r.Start_Time__c, Appointment_Slot__r.End_Time__c,
                   Appointment_Slot__r.Id
            FROM ServiceAppointment
            WHERE (ParentRecordId = :accountId OR ContactId = :contactId)
            AND Status IN ('Scheduled', 'Pending')
            ORDER BY SchedStartTime DESC
        ];

        return appointments;
    }

    private static CancellationResponse cancelAppointment(String appointmentNumberInput, List<ServiceAppointment> patientAppointments, String patientName) {
        CancellationResponse response = new CancellationResponse();

        String requestedAppointmentNumber = String.isBlank(appointmentNumberInput)
            ? ''
            : appointmentNumberInput.trim().toLowerCase();

        ServiceAppointment appointmentToCancel = null;
        for (ServiceAppointment appt : patientAppointments) {
            if (!String.isBlank(appt.AppointmentNumber) && appt.AppointmentNumber.trim().toLowerCase() == requestedAppointmentNumber) {
                appointmentToCancel = appt;
                break;
            }
        }

        if (appointmentToCancel == null) {
            response.status = 'FAILED';
            response.message = 'Appointment Number not found or does not belong to this patient.';
            return response;
        }

        try {
            // Update appointment status to Cancelled
            appointmentToCancel.Status = 'Canceled';
            update appointmentToCancel;

            // Mark the slot as available again
            if (appointmentToCancel.Appointment_Slot__r != null && appointmentToCancel.Appointment_Slot__r.Id != null) {
                Appointment_Slot__c slot = new Appointment_Slot__c(
                    Id = appointmentToCancel.Appointment_Slot__r.Id,
                    Status__c = 'Available'
                );
                update slot;
            }

            response.status = 'SUCCESS';
            response.message = 'Appointment cancelled successfully.';
            response.appointmentDetails = buildCancellationConfirmation(patientName, appointmentToCancel);

            return response;
        } catch (Exception e) {
            response.status = 'FAILED';
            response.message = 'Error cancelling appointment: ' + e.getMessage();
            return response;
        }
    }

    private static String buildAppointmentList(String patientName, List<ServiceAppointment> appointments) {
        List<String> appointmentLines = new List<String>();
        Integer counter = 1;

        appointmentLines.add('Booked Appointments for ' + patientName + ':\n');
        appointmentLines.add('════════════════════════════════════════════\n');

        for (ServiceAppointment appointment : appointments) {
            String appointmentInfo = 'Appointment ' + counter + ':\n' +
                'ID: ' + appointment.Id + '\n' +
                'Appointment Number: ' + valueOrDefault(appointment.AppointmentNumber, 'N/A') + '\n' +
                'Status: ' + valueOrDefault(appointment.Status, 'N/A') + '\n' +
                'Doctor: ' + valueOrDefault(getProviderName(appointment), 'N/A') + '\n' +
                'Hospital: ' + valueOrDefault(getFacilityName(appointment), 'N/A') + '\n' +
                'Date: ' + getAppointmentDate(appointment) + '\n' +
                'Time: ' + getAppointmentTime(appointment) + '\n' +
                'Slot: ' + valueOrDefault(getSlotName(appointment), 'N/A') + '\n';

            appointmentLines.add(appointmentInfo);
            counter++;
        }

        appointmentLines.add('════════════════════════════════════════════\n');
        appointmentLines.add('Please provide the Appointment Number from above to cancel.');

        return String.join(appointmentLines, '');
    }

    private static String buildCancellationConfirmation(String patientName, ServiceAppointment appointment) {
        return 'Appointment Cancellation Confirmation\n\n' +
               '════════════════════════════════════\n' +
               'Patient Name: ' + patientName + '\n' +
               'Appointment ID: ' + appointment.Id + '\n' +
               'Appointment Number: ' + valueOrDefault(appointment.AppointmentNumber, 'N/A') + '\n' +
               'Status: Cancelled\n' +
               'Doctor: ' + valueOrDefault(getProviderName(appointment), 'N/A') + '\n' +
               'Hospital: ' + valueOrDefault(getFacilityName(appointment), 'N/A') + '\n' +
               'Original Date: ' + getAppointmentDate(appointment) + '\n' +
               'Original Time: ' + getAppointmentTime(appointment) + '\n' +
               'Slot Status: Now Available\n\n' +
               'The time slot has been released and is now available for other patients.\n' +
               'You can book a new appointment if needed.\n' +
               '════════════════════════════════════';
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
        return appointment.SchedStartTime == null ? 'N/A' : appointment.SchedStartTime.format('dd/MM/yyyy');
    }

    private static String getAppointmentTime(ServiceAppointment appointment) {
        if (appointment.Appointment_Slot__r != null && appointment.Appointment_Slot__r.Start_Time__c != null && appointment.Appointment_Slot__r.End_Time__c != null) {
            return formatTime(appointment.Appointment_Slot__r.Start_Time__c) + ' - ' + formatTime(appointment.Appointment_Slot__r.End_Time__c);
        }

        if (appointment.SchedStartTime != null && appointment.SchedEndTime != null) {
            return appointment.SchedStartTime.format('hh:mm a') + ' - ' + appointment.SchedEndTime.format('hh:mm a');
        }

        return 'N/A';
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

    private static String valueOrDefault(String value, String fallback) {
        return String.isBlank(value) ? fallback : value;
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