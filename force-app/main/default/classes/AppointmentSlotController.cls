public without sharing class AppointmentSlotController {
    public class SlotAvailabilityRequest {
        @InvocableVariable(required=true)
        public String doctorName;
        @InvocableVariable(required=true)
        public Date appointmentDate;
    }

    public class SlotAvailabilityResponse {
        @InvocableVariable
        public String availableSlots;
        @InvocableVariable
        public Integer slotCount;
        @InvocableVariable
        public String doctorInfo;
    }

    @InvocableMethod(label='Get Available Appointment Slots')
    public static List<SlotAvailabilityResponse> getAvailableSlots(List<SlotAvailabilityRequest> requests) {
        List<SlotAvailabilityResponse> results = new List<SlotAvailabilityResponse>();

        // Process each request individually to ensure proper filtering by both doctor and date
        for (SlotAvailabilityRequest request : requests) {
            results.add(processIndividualSlotRequest(request));
        }

        return results;
    }

    private static SlotAvailabilityResponse processIndividualSlotRequest(SlotAvailabilityRequest request) {
        SlotAvailabilityResponse response = new SlotAvailabilityResponse();

        // Validate input parameters
        if (String.isBlank(request.doctorName)) {
            response.availableSlots = 'Please provide a doctor name.';
            response.slotCount = 0;
            return response;
        }

        if (request.appointmentDate == null) {
            response.availableSlots = 'Please provide an appointment date.';
            response.slotCount = 0;
            return response;
        }

        // Validate date is not in the past
        if (request.appointmentDate < Date.today()) {
            response.availableSlots = 'Appointment date cannot be in the past. Please select a future date.';
            response.slotCount = 0;
            return response;
        }

        // Find the specific doctor by name
        List<HealthcareProvider> doctors = [
            SELECT Id, Name
            FROM HealthcareProvider
            WHERE Name = :request.doctorName
            LIMIT 1
        ];

        if (doctors.isEmpty()) {
            response.availableSlots = 'Doctor "' + request.doctorName + '" not found in our system.';
            response.slotCount = 0;
            return response;
        }

        HealthcareProvider doctor = doctors[0];
        response.doctorInfo = doctor.Name;

        // Query appointment slots specifically for this doctor and date combination
        List<Appointment_Slot__c> appointmentSlots = [
            SELECT Id, Name, Healthcare_Provider__c, Appointment_Date__c, Start_Time__c, End_Time__c, Status__c
            FROM Appointment_Slot__c
            WHERE Healthcare_Provider__c = :doctor.Id
            AND Appointment_Date__c = :request.appointmentDate
            ORDER BY Start_Time__c
        ];

        if (appointmentSlots.isEmpty()) {
            response.availableSlots = 'No appointment slots are configured for Dr. ' + doctor.Name + ' on ' + request.appointmentDate.format() + '.';
            response.slotCount = 0;
            return response;
        }

        // Filter and collect available slots
        List<String> availableSlotTimes = new List<String>();
        for (Appointment_Slot__c slot : appointmentSlots) {
            // Only include slots that are explicitly marked as "Available"
            if ('Available'.equalsIgnoreCase(slot.Status__c)) {
                String slotInfo = slot.Name + ' - ' + formatTime(slot.Start_Time__c) + ' to ' + formatTime(slot.End_Time__c);
                availableSlotTimes.add(slotInfo);
            }
        }

        response.slotCount = availableSlotTimes.size();

        if (availableSlotTimes.isEmpty()) {
            response.availableSlots = 'All appointment slots for Dr. ' + doctor.Name + ' on ' + request.appointmentDate.format() + ' are currently booked. Please try a different date.';
        } else {
            response.availableSlots = 'Available appointment slots for Dr. ' + doctor.Name + ' on ' + request.appointmentDate.format() + ':\n' +
                                    String.join(availableSlotTimes, '\n') +
                                    '\n\nTotal available slots: ' + availableSlotTimes.size();
        }

        return response;
    }

    private static String formatTime(Time t) {
        if (t == null) return '';
        Integer hour = t.hour();
        Integer minute = t.minute();
        String amPm = hour >= 12 ? 'PM' : 'AM';
        hour = hour > 12 ? hour - 12 : (hour == 0 ? 12 : hour);
        return hour + ':' + (minute < 10 ? '0' : '') + minute + ' ' + amPm;
    }
}