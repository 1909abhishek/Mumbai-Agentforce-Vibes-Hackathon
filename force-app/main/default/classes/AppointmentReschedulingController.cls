public without sharing class AppointmentReschedulingController {
    public class RescheduleRequest {
        @InvocableVariable(required=true)
        public String patientName;

        @InvocableVariable(required=true)
        public String mobileNumber;

        @InvocableVariable(required=false)
        public String appointmentId;

        @InvocableVariable(required=false)
        public Date appointmentDate;

        @InvocableVariable(required=false)
        public String newDoctorName;

        @InvocableVariable(required=false)
        public String newFacilityName;

        @InvocableVariable(required=false)
        public String newSlotName;

        @InvocableVariable(required=false)
        public Date newAppointmentDate;
    }

    public class RescheduleResponse {
        @InvocableVariable
        public String status;

        @InvocableVariable
        public String message;

        @InvocableVariable
        public String appointmentDetails;

        @InvocableVariable
        public String appointmentId;
    }

    @InvocableMethod(label='Reschedule Appointment' description='Lists and reschedules booked appointments for a patient')
    public static List<RescheduleResponse> rescheduleAppointment(List<RescheduleRequest> requests) {
        List<RescheduleResponse> responses = new List<RescheduleResponse>();

        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        for (RescheduleRequest request : requests) {
            responses.add(processRequest(request));
        }

        return responses;
    }

    private static RescheduleResponse processRequest(RescheduleRequest request) {
        RescheduleResponse response = new RescheduleResponse();

        if (String.isBlank(request.patientName) || String.isBlank(request.mobileNumber)) {
            response.status = 'FAILED';
            response.message = 'Patient name and mobile number are required.';
            return response;
        }

        Account patientAccount = findPatientAccount(request.patientName, request.mobileNumber);
        if (patientAccount == null) {
            response.status = 'NOT_FOUND';
            response.message = 'No patient account found for provided name and mobile number.';
            return response;
        }

        List<ServiceAppointment> patientAppointments = fetchPatientAppointments(
            patientAccount.Id,
            patientAccount.PersonContactId,
            request.appointmentDate
        );
        if (patientAppointments.isEmpty()) {
            response.status = 'NOT_FOUND';
            response.message = request.appointmentDate == null
                ? 'No scheduled appointments found for ' + request.patientName + '.'
                : 'No scheduled appointments found for ' + request.patientName + ' on ' + request.appointmentDate.format() + '.';
            return response;
        }

        if (String.isBlank(request.appointmentId)) {
            response.status = 'SELECT_APPOINTMENT';
            response.message = 'Please provide appointment ID/appointment number/reference number and preferred new appointment date.';
            response.appointmentDetails = buildAppointmentList(request.patientName, patientAppointments);
            return response;
        }

        ServiceAppointment selectedAppointment = findAppointmentByIdOrNumberOrIndex(patientAppointments, request.appointmentId);
        if (selectedAppointment == null) {
            response.status = 'FAILED';
            response.message = 'Appointment not found for provided appointment ID/number/reference.';
            response.appointmentDetails = buildAppointmentList(request.patientName, patientAppointments);
            return response;
        }

        if (request.newAppointmentDate == null) {
            response.status = 'NEED_NEW_DATE';
            response.appointmentId = selectedAppointment.Id;
            response.message = 'Please provide newAppointmentDate to view available slots for rescheduling.';
            response.appointmentDetails = buildSingleAppointmentDetails(selectedAppointment);
            return response;
        }

        List<Appointment_Slot__c> availableSlots = fetchAvailableSlotsForReschedule(selectedAppointment, request.newAppointmentDate);
        if (availableSlots.isEmpty()) {
            response.status = 'NOT_FOUND';
            response.appointmentId = selectedAppointment.Id;
            response.message = 'No available slots found on ' + request.newAppointmentDate.format() + ' for the selected appointment.';
            response.appointmentDetails = buildSingleAppointmentDetails(selectedAppointment);
            return response;
        }

        if (String.isBlank(request.newSlotName)) {
            response.status = 'SELECT_NEW_SLOT';
            response.appointmentId = selectedAppointment.Id;
            response.message = 'Please provide available slot ID/name/reference number to complete rescheduling.';
            response.appointmentDetails = buildAvailableSlotList(request.newAppointmentDate, availableSlots);
            return response;
        }

        Appointment_Slot__c selectedNewSlot = findSlotByIdNameOrIndex(availableSlots, request.newSlotName);
        if (selectedNewSlot == null) {
            response.status = 'FAILED';
            response.appointmentId = selectedAppointment.Id;
            response.message = 'Selected slot not found in available slot list.';
            response.appointmentDetails = buildAvailableSlotList(request.newAppointmentDate, availableSlots);
            return response;
        }

        if (selectedAppointment.Appointment_Slot__c == selectedNewSlot.Id) {
            response.status = 'FAILED';
            response.message = 'Selected appointment is already mapped to this slot.';
            return response;
        }

        if (selectedNewSlot.Appointment_Date__c == null || selectedNewSlot.Start_Time__c == null || selectedNewSlot.End_Time__c == null) {
            response.status = 'FAILED';
            response.message = 'Selected slot has incomplete date/time details. Please choose another available slot.';
            return response;
        }

        return performReschedule(selectedAppointment, selectedNewSlot, request.patientName);
    }

    private static RescheduleResponse performReschedule(
        ServiceAppointment selectedAppointment,
        Appointment_Slot__c selectedNewSlot,
        String patientName
    ) {
        RescheduleResponse response = new RescheduleResponse();

        Savepoint sp = Database.setSavepoint();
        try {
            Id oldSlotId = selectedAppointment.Appointment_Slot__c;

            Datetime startDateTime = Datetime.newInstance(selectedNewSlot.Appointment_Date__c, selectedNewSlot.Start_Time__c);
            Datetime endDateTime = Datetime.newInstance(selectedNewSlot.Appointment_Date__c, selectedNewSlot.End_Time__c);

            ServiceAppointment newAppointment = new ServiceAppointment(
                ContactId = selectedAppointment.ContactId,
                ParentRecordId = selectedAppointment.ParentRecordId,
                Healthcare_Provider__c = selectedNewSlot.Healthcare_Provider__c == null
                    ? selectedAppointment.Healthcare_Provider__c
                    : selectedNewSlot.Healthcare_Provider__c,
                Healthcare_Facility__c = selectedAppointment.Healthcare_Facility__c,
                Appointment_Slot__c = selectedNewSlot.Id,
                SchedStartTime = startDateTime,
                SchedEndTime = endDateTime,
                Duration = (Integer)((endDateTime.getTime() - startDateTime.getTime()) / 60000),
                Status = 'Scheduled',
                Subject = selectedAppointment.Subject,
                Description = buildDescriptionFromAppointment(selectedAppointment, selectedNewSlot),
                Phone = selectedAppointment.Phone,
                Email = selectedAppointment.Email,
                Comments = 'Rescheduled via Agentforce Patient Agent. Previous Appointment ID: ' + selectedAppointment.Id
            );
            insert newAppointment;

            ServiceAppointment oldAppointmentToCancel = new ServiceAppointment(
                Id = selectedAppointment.Id,
                Status = 'Cancelled'
            );
            update oldAppointmentToCancel;

            List<Appointment_Slot__c> slotsToUpdate = new List<Appointment_Slot__c>();
            slotsToUpdate.add(new Appointment_Slot__c(Id = selectedNewSlot.Id, Status__c = 'Booked'));

            if (oldSlotId != null && oldSlotId != selectedNewSlot.Id) {
                slotsToUpdate.add(new Appointment_Slot__c(Id = oldSlotId, Status__c = 'Available'));
            }
            update slotsToUpdate;

            response.status = 'SUCCESS';
            response.appointmentId = newAppointment.Id;
            response.message = 'Appointment rescheduled successfully. Old appointment has been cancelled.';
            response.appointmentDetails = buildRescheduleConfirmation(
                patientName,
                selectedAppointment,
                newAppointment,
                selectedNewSlot
            );
            return response;
        } catch (Exception e) {
            Database.rollback(sp);
            response.status = 'FAILED';
            response.message = 'Error while rescheduling appointment: ' + e.getMessage();
            return response;
        }
    }

    private static Account findPatientAccount(String patientName, String mobileNumber) {
        String firstName = extractFirstName(patientName);
        String lastName = extractLastName(patientName);
        String normalizedPhone = normalizePhone(mobileNumber);

        List<Account> candidates;
        if (String.isBlank(lastName)) {
            candidates = [
                SELECT Id, FirstName, LastName, PersonMobilePhone, PersonContactId
                FROM Account
                WHERE IsPersonAccount = true AND FirstName = :firstName
                LIMIT 25
            ];
        } else {
            candidates = [
                SELECT Id, FirstName, LastName, PersonMobilePhone, PersonContactId
                FROM Account
                WHERE IsPersonAccount = true AND FirstName = :firstName AND LastName = :lastName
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

    private static List<ServiceAppointment> fetchPatientAppointments(Id accountId, Id contactId, Date appointmentDateFilter) {
        if (appointmentDateFilter == null) {
            return [
                SELECT Id, AppointmentNumber, Status, Subject, SchedStartTime, SchedEndTime,
                       ParentRecordId, ContactId, Appointment_Slot__c,
                       Healthcare_Provider__c, Healthcare_Facility__c,
                       Healthcare_Provider__r.Name, Healthcare_Facility__r.Name,
                       Appointment_Slot__r.Name, Appointment_Slot__r.Appointment_Date__c,
                       Appointment_Slot__r.Start_Time__c, Appointment_Slot__r.End_Time__c,
                       Phone, Email
                FROM ServiceAppointment
                WHERE (ParentRecordId = :accountId OR ContactId = :contactId)
                AND Status IN ('Scheduled', 'Pending')
                ORDER BY SchedStartTime DESC
            ];
        }

        return [
            SELECT Id, AppointmentNumber, Status, Subject, SchedStartTime, SchedEndTime,
                   ParentRecordId, ContactId, Appointment_Slot__c,
                   Healthcare_Provider__c, Healthcare_Facility__c,
                   Healthcare_Provider__r.Name, Healthcare_Facility__r.Name,
                   Appointment_Slot__r.Name, Appointment_Slot__r.Appointment_Date__c,
                   Appointment_Slot__r.Start_Time__c, Appointment_Slot__r.End_Time__c,
                   Phone, Email
            FROM ServiceAppointment
            WHERE (ParentRecordId = :accountId OR ContactId = :contactId)
            AND Status IN ('Scheduled', 'Pending')
            AND Appointment_Slot__r.Appointment_Date__c = :appointmentDateFilter
            ORDER BY SchedStartTime DESC
        ];
    }

    private static ServiceAppointment findAppointmentByIdOrNumberOrIndex(List<ServiceAppointment> appointments, String inputValue) {
        String requestedValue = String.isBlank(inputValue) ? '' : inputValue.trim().toLowerCase();
        if (String.isBlank(requestedValue)) {
            return null;
        }

        Integer requestedIndex;
        try {
            requestedIndex = Integer.valueOf(requestedValue);
        } catch (Exception e) {
            requestedIndex = null;
        }

        if (requestedIndex != null && requestedIndex >= 1 && requestedIndex <= appointments.size()) {
            return appointments[requestedIndex - 1];
        }

        for (ServiceAppointment appt : appointments) {
            if (String.valueOf(appt.Id).toLowerCase() == requestedValue ||
                (!String.isBlank(appt.AppointmentNumber) && appt.AppointmentNumber.trim().toLowerCase() == requestedValue)) {
                return appt;
            }
        }
        return null;
    }

    private static List<Appointment_Slot__c> fetchAvailableSlotsForReschedule(ServiceAppointment selectedAppointment, Date targetDate) {
        if (targetDate == null) {
            return new List<Appointment_Slot__c>();
        }

        if (selectedAppointment.Healthcare_Provider__c == null) {
            return [
                SELECT Id, Name, Healthcare_Provider__c, Healthcare_Provider__r.Name,
                       Appointment_Date__c, Start_Time__c, End_Time__c, Status__c
                FROM Appointment_Slot__c
                WHERE Appointment_Date__c = :targetDate
                AND Status__c = 'Available'
                ORDER BY Start_Time__c ASC
                LIMIT 25
            ];
        }

        return [
            SELECT Id, Name, Healthcare_Provider__c, Healthcare_Provider__r.Name,
                   Appointment_Date__c, Start_Time__c, End_Time__c, Status__c
            FROM Appointment_Slot__c
            WHERE Appointment_Date__c = :targetDate
            AND Healthcare_Provider__c = :selectedAppointment.Healthcare_Provider__c
            AND Status__c = 'Available'
            ORDER BY Start_Time__c ASC
            LIMIT 25
        ];
    }

    private static Appointment_Slot__c findSlotByIdNameOrIndex(List<Appointment_Slot__c> slots, String inputValue) {
        String requestedValue = String.isBlank(inputValue) ? '' : inputValue.trim().toLowerCase();
        if (String.isBlank(requestedValue)) {
            return null;
        }

        Integer requestedIndex;
        try {
            requestedIndex = Integer.valueOf(requestedValue);
        } catch (Exception e) {
            requestedIndex = null;
        }

        if (requestedIndex != null && requestedIndex >= 1 && requestedIndex <= slots.size()) {
            return slots[requestedIndex - 1];
        }

        for (Appointment_Slot__c slot : slots) {
            if (String.valueOf(slot.Id).toLowerCase() == requestedValue ||
                (!String.isBlank(slot.Name) && slot.Name.trim().toLowerCase() == requestedValue)) {
                return slot;
            }
        }
        return null;
    }

    private static String buildAvailableSlotList(Date newDate, List<Appointment_Slot__c> availableSlots) {
        List<String> lines = new List<String>();
        lines.add('Available slots on ' + newDate.format() + ':\n');

        Integer indexNo = 1;
        for (Appointment_Slot__c slot : availableSlots) {
            lines.add(
                'Slot ' + indexNo + ':\n' +
                'Reference Number: ' + indexNo + '\n' +
                'ID: ' + slot.Id + '\n' +
                'Slot Name: ' + valueOrDefault(slot.Name, 'N/A') + '\n' +
                'Doctor: ' + valueOrDefault(slot.Healthcare_Provider__r == null ? null : slot.Healthcare_Provider__r.Name, 'N/A') + '\n' +
                'Date: ' + (slot.Appointment_Date__c == null ? 'N/A' : slot.Appointment_Date__c.format()) + '\n' +
                'Time: ' + formatTime(slot.Start_Time__c) + ' - ' + formatTime(slot.End_Time__c) + '\n'
            );
            indexNo++;
        }

        lines.add('Provide Slot ID, Slot Name, or Reference Number from the list above.');
        return String.join(lines, '\n');
    }

    private static String buildAppointmentList(String patientName, List<ServiceAppointment> appointments) {
        List<String> lines = new List<String>();
        lines.add('Booked appointments for ' + patientName + ':\n');

        Integer indexNo = 1;
        for (ServiceAppointment appt : appointments) {
            lines.add(
                'Appointment ' + indexNo + ':\n' +
                'Reference Number: ' + indexNo + '\n' +
                'ID: ' + appt.Id + '\n' +
                'Appointment Number: ' + valueOrDefault(appt.AppointmentNumber, 'N/A') + '\n' +
                'Doctor: ' + valueOrDefault(getProviderName(appt), 'N/A') + '\n' +
                'Hospital: ' + valueOrDefault(getFacilityName(appt), 'N/A') + '\n' +
                'Date: ' + getDateText(appt) + '\n' +
                'Time: ' + getTimeText(appt) + '\n' +
                'Slot: ' + valueOrDefault(getSlotName(appt), 'N/A') + '\n'
            );
            indexNo++;
        }

        lines.add('Provide appointment ID/appointment number/reference number and preferred new appointment date.');
        return String.join(lines, '\n');
    }

    private static String buildSingleAppointmentDetails(ServiceAppointment appt) {
        return 'Selected Appointment:\n' +
               'ID: ' + appt.Id + '\n' +
               'Appointment Number: ' + valueOrDefault(appt.AppointmentNumber, 'N/A') + '\n' +
               'Doctor: ' + valueOrDefault(getProviderName(appt), 'N/A') + '\n' +
               'Hospital: ' + valueOrDefault(getFacilityName(appt), 'N/A') + '\n' +
               'Date: ' + getDateText(appt) + '\n' +
               'Time: ' + getTimeText(appt);
    }

    private static String buildRescheduleConfirmation(
        String patientName,
        ServiceAppointment oldAppointment,
        ServiceAppointment newAppointment,
        Appointment_Slot__c newSlot
    ) {
        String doctorName = valueOrDefault(getProviderName(oldAppointment), 'N/A');
        String facilityName = valueOrDefault(getFacilityName(oldAppointment), 'N/A');

        return 'Appointment Rescheduled Successfully!\n\n' +
               'Patient Name: ' + patientName + '\n' +
               'Old Appointment ID: ' + oldAppointment.Id + ' (Cancelled)\n' +
               'New Appointment ID: ' + newAppointment.Id + '\n' +
               'Doctor: ' + doctorName + '\n' +
               'Hospital: ' + facilityName + '\n' +
               'New Date: ' + (newSlot.Appointment_Date__c == null ? 'N/A' : newSlot.Appointment_Date__c.format()) + '\n' +
               'New Time: ' + formatTime(newSlot.Start_Time__c) + ' - ' + formatTime(newSlot.End_Time__c) + '\n' +
               'New Slot: ' + valueOrDefault(newSlot.Name, 'N/A') + '\n\n' +
               'Old slot is now available for booking.';
    }

    private static String buildDescriptionFromAppointment(ServiceAppointment appointment, Appointment_Slot__c slot) {
        String providerName = valueOrDefault(getProviderName(appointment), 'N/A');
        String facilityName = valueOrDefault(getFacilityName(appointment), 'N/A');

        return 'Medical Appointment Details:\n' +
             'Date: ' + (slot.Appointment_Date__c == null ? 'N/A' : slot.Appointment_Date__c.format()) + '\n' +
               'Time: ' + formatTime(slot.Start_Time__c) + ' - ' + formatTime(slot.End_Time__c) + '\n' +
               'Healthcare Provider: ' + providerName + '\n' +
               'Facility: ' + facilityName;
    }

    private static String getProviderName(ServiceAppointment appt) {
        return appt.Healthcare_Provider__r == null ? null : appt.Healthcare_Provider__r.Name;
    }

    private static String getFacilityName(ServiceAppointment appt) {
        return appt.Healthcare_Facility__r == null ? null : appt.Healthcare_Facility__r.Name;
    }

    private static String getSlotName(ServiceAppointment appt) {
        return appt.Appointment_Slot__r == null ? null : appt.Appointment_Slot__r.Name;
    }

    private static String getDateText(ServiceAppointment appt) {
        if (appt.Appointment_Slot__r != null && appt.Appointment_Slot__r.Appointment_Date__c != null) {
            return appt.Appointment_Slot__r.Appointment_Date__c.format();
        }
        return appt.SchedStartTime == null ? 'N/A' : appt.SchedStartTime.format('dd/MM/yyyy');
    }

    private static String getTimeText(ServiceAppointment appt) {
        if (appt.Appointment_Slot__r != null && appt.Appointment_Slot__r.Start_Time__c != null && appt.Appointment_Slot__r.End_Time__c != null) {
            return formatTime(appt.Appointment_Slot__r.Start_Time__c) + ' - ' + formatTime(appt.Appointment_Slot__r.End_Time__c);
        }
        if (appt.SchedStartTime != null && appt.SchedEndTime != null) {
            return appt.SchedStartTime.format('hh:mm a') + ' - ' + appt.SchedEndTime.format('hh:mm a');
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