public without sharing class DoctorsController {
    public class DoctorSearchRequest {
        @InvocableVariable(required=true)
        public String doctorName;

        @InvocableVariable(required=false)
        public Date appointmentDate;
    }

    public class DoctorSearchResponse {
        @InvocableVariable
        public String status;

        @InvocableVariable
        public String message;

        @InvocableVariable
        public String doctorDetails;

        @InvocableVariable
        public Integer doctorCount;
    }

    @InvocableMethod(label='Fetch Available Doctors' description='Fetches available doctors by doctor name and optional date')
    public static List<DoctorSearchResponse> fetchAvailableDoctors(List<DoctorSearchRequest> requests) {
        List<DoctorSearchResponse> responses = new List<DoctorSearchResponse>();
        if (requests == null || requests.isEmpty()) {
            return responses;
        }

        // Prepare unique search names and dates for cache-based lookups
        Set<String> uniqueNames = new Set<String>();
        Set<Date> requestedDates = new Set<Date>();
        for (DoctorSearchRequest request : requests) {
            if (request != null && String.isNotBlank(request.doctorName)) {
                uniqueNames.add(request.doctorName.trim().toLowerCase());
            }
            if (request != null && request.appointmentDate != null) {
                requestedDates.add(request.appointmentDate);
            }
        }

        // Query all doctors once and filter in Apex for flexible matching
        List<HealthcareProvider> allDoctors = [
            SELECT Id, Name
            FROM HealthcareProvider
            WHERE Name != null
            ORDER BY Name ASC
        ];

        // Build available-slot doctor sets (date-specific + any-date)
        Set<Id> anyDateAvailableDoctorIds = new Set<Id>();
        Map<Date, Set<Id>> dateToAvailableDoctorIds = new Map<Date, Set<Id>>();

        for (Appointment_Slot__c slot : [
            SELECT Id, Healthcare_Provider__c, Appointment_Date__c
            FROM Appointment_Slot__c
            WHERE Status__c = 'Available'
            AND Healthcare_Provider__c != null
        ]) {
            anyDateAvailableDoctorIds.add(slot.Healthcare_Provider__c);

            if (slot.Appointment_Date__c != null) {
                if (!dateToAvailableDoctorIds.containsKey(slot.Appointment_Date__c)) {
                    dateToAvailableDoctorIds.put(slot.Appointment_Date__c, new Set<Id>());
                }
                dateToAvailableDoctorIds.get(slot.Appointment_Date__c).add(slot.Healthcare_Provider__c);
            }
        }

        // Cache matches per unique search text and date combo
        Map<String, List<HealthcareProvider>> keyToDoctors = new Map<String, List<HealthcareProvider>>();
        for (String searchName : uniqueNames) {
            for (Date dateValue : requestedDates) {
                String key = buildCacheKey(searchName, dateValue);
                keyToDoctors.put(key, filterDoctors(allDoctors, searchName, dateValue, anyDateAvailableDoctorIds, dateToAvailableDoctorIds));
            }

            // Also cache no-date lookups
            keyToDoctors.put(
                buildCacheKey(searchName, null),
                filterDoctors(allDoctors, searchName, null, anyDateAvailableDoctorIds, dateToAvailableDoctorIds)
            );
        }

        // Build response for each request in original order
        for (DoctorSearchRequest request : requests) {
            DoctorSearchResponse response = new DoctorSearchResponse();

            if (request == null || String.isBlank(request.doctorName)) {
                response.status = 'FAILED';
                response.message = 'Doctor name is required.';
                response.doctorCount = 0;
                responses.add(response);
                continue;
            }

            String normalizedName = request.doctorName.trim().toLowerCase();
            String responseKey = buildCacheKey(normalizedName, request.appointmentDate);
            List<HealthcareProvider> matchedDoctors = keyToDoctors.containsKey(responseKey)
                ? keyToDoctors.get(responseKey)
                : new List<HealthcareProvider>();

            response.doctorCount = matchedDoctors.size();
            if (matchedDoctors.isEmpty()) {
                response.status = 'NOT_FOUND';
                response.message = request.appointmentDate == null
                    ? 'No available doctors found for name "' + request.doctorName + '".'
                    : 'No available doctors found for name "' + request.doctorName + '" on ' + request.appointmentDate.format() + '.';
                response.doctorDetails = '';
            } else {
                response.status = 'SUCCESS';
                response.message = request.appointmentDate == null
                    ? 'Available doctors found.'
                    : 'Available doctors found for ' + request.appointmentDate.format() + '.';
                response.doctorDetails = buildDoctorList(matchedDoctors);
            }

            responses.add(response);
        }

        return responses;
    }

    private static List<HealthcareProvider> filterDoctors(
        List<HealthcareProvider> allDoctors,
        String normalizedSearchName,
        Date appointmentDate,
        Set<Id> anyDateAvailableDoctorIds,
        Map<Date, Set<Id>> dateToAvailableDoctorIds
    ) {
        List<HealthcareProvider> filtered = new List<HealthcareProvider>();

        Set<Id> availableDoctorIds = appointmentDate == null
            ? anyDateAvailableDoctorIds
            : (dateToAvailableDoctorIds.containsKey(appointmentDate)
                ? dateToAvailableDoctorIds.get(appointmentDate)
                : new Set<Id>());

        for (HealthcareProvider doctor : allDoctors) {
            String name = doctor.Name == null ? '' : doctor.Name.toLowerCase();
            if (name.contains(normalizedSearchName) && availableDoctorIds.contains(doctor.Id)) {
                filtered.add(doctor);
            }
        }

        return filtered;
    }

    private static String buildDoctorList(List<HealthcareProvider> doctors) {
        List<String> lines = new List<String>();
        Integer indexNo = 1;

        for (HealthcareProvider doctor : doctors) {
            lines.add(
                'Doctor ' + indexNo + ':\n' +
                'Reference Number: ' + indexNo + '\n' +
                'Doctor ID: ' + doctor.Id + '\n' +
                'Doctor Name: ' + doctor.Name + '\n'
            );
            indexNo++;
        }

        return String.join(lines, '\n');
    }

    private static String buildCacheKey(String normalizedName, Date appointmentDate) {
        return normalizedName + '|' + (appointmentDate == null ? 'ALL_DATES' : String.valueOf(appointmentDate));

    }
}