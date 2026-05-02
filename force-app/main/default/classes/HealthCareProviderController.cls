public without sharing class HealthCareProviderController {
    public class SpecialtyRequest {
        @InvocableVariable(required=true)
        public String specialty;
    }

    public class SpecialtyResponse {
        @InvocableVariable
        public String doctorNames;
    }

    @InvocableMethod(label='Get Doctors by Specialty')
    public static List<SpecialtyResponse> getProvidersBySpecialty(List<SpecialtyRequest> requests) {
        List<SpecialtyResponse> results = new List<SpecialtyResponse>();

        for (SpecialtyRequest request : requests) {
            SpecialtyResponse response = new SpecialtyResponse();

            if (String.isBlank(request.specialty)) {
                response.doctorNames = 'Please specify a valid specialty to search for doctors.';
                results.add(response);
                continue;
            }

            List<HealthcareProvider> providers = [
                SELECT Name
                FROM HealthcareProvider
                WHERE Specialist__c = :request.specialty
                ORDER BY Name
                LIMIT 500
            ];

            if (providers.isEmpty()) {
                response.doctorNames = 'No doctors were found for "' + request.specialty + '".';
            } else {
                List<String> names = new List<String>();
                for (HealthcareProvider provider : providers) {
                    names.add(provider.Name);
                }
                response.doctorNames = 'Found ' + providers.size() + ' doctor' + (providers.size() == 1 ? '' : 's') + ' for "' + request.specialty + '": ' + String.join(names, ', ');
            }

            results.add(response);
        }

        return results;
    }
}