public without sharing class HealthcarePractitionerFacilityController {
    public class FacilityDoctorRequest {
        @InvocableVariable(required=true)
        public String facilityName;
    }

    public class FacilityDoctorResponse {
        @InvocableVariable
        public String doctorNames;
    }

    @InvocableMethod(label='Get Doctors by Healthcare Facility')
    public static List<FacilityDoctorResponse> getDoctorsByFacility(List<FacilityDoctorRequest> requests) {
        List<FacilityDoctorResponse> results = new List<FacilityDoctorResponse>();

        for (FacilityDoctorRequest request : requests) {
            FacilityDoctorResponse response = new FacilityDoctorResponse();

            if (String.isBlank(request.facilityName)) {
                response.doctorNames = 'Please specify a valid healthcare facility name to search for doctors.';
                results.add(response);
                continue;
            }

            // Query HealthcareProvider records associated with the facility
            // Assuming HealthcareProvider has a lookup to HealthcareFacility via Facility__c field
            List<HealthcareProvider> providers = [
                SELECT Name, Specialist__c
                FROM HealthcareProvider
                WHERE Healthcare_Facility__r.Name = :request.facilityName
                ORDER BY Name
                LIMIT 500
            ];

            if (providers.isEmpty()) {
                response.doctorNames = 'No doctors were found at "' + request.facilityName + '".';
            } else {
                List<String> names = new List<String>();
                for (HealthcareProvider provider : providers) {
                    String specialty = String.isBlank(provider.Specialist__c) ? '' : ' (' + provider.Specialist__c + ')';
                    names.add(provider.Name + specialty);
                }
                response.doctorNames = 'Found ' + providers.size() + ' doctor' + (providers.size() == 1 ? '' : 's') + ' at "' + request.facilityName + '": ' + String.join(names, ', ');
            }

            results.add(response);
        }

        return results;
    }
}