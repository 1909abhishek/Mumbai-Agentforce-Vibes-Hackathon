public without sharing class HealthCareFacilityController {
    public class FacilityRequest {
        @InvocableVariable(required=true)
        public String location;
    }

    public class FacilityResponse {
        @InvocableVariable
        public String facilityNames;
    }

    @InvocableMethod(label='Get Healthcare Facilities by State')
    public static List<FacilityResponse> getFacilitiesByState(List<FacilityRequest> requests) {
        List<FacilityResponse> results = new List<FacilityResponse>();

        for (FacilityRequest request : requests) {
            FacilityResponse response = new FacilityResponse();

            if (String.isBlank(request.location)) {
                response.facilityNames = 'Please specify a valid city or state to search for healthcare facilities.';
                results.add(response);
                continue;
            }

            String locationInput = request.location.trim();

            // First try matching City__c (more specific), then fall back to State__c
            List<HealthcareFacility> facilities = [
                SELECT Name
                FROM HealthcareFacility
                WHERE City__c = :locationInput
                ORDER BY Name
                LIMIT 500
            ];

            String matchedOn = 'city';
            if (facilities.isEmpty()) {
                facilities = [
                    SELECT Name
                    FROM HealthcareFacility
                    WHERE State__c = :locationInput
                    ORDER BY Name
                    LIMIT 500
                ];
                matchedOn = 'state';
            }

            if (facilities.isEmpty()) {
                response.facilityNames = 'No healthcare facilities were found in "' + locationInput + '".';
            } else {
                List<String> names = new List<String>();
                for (HealthcareFacility facility : facilities) {
                    names.add(facility.Name);
                }
                String label = 'Found ' + facilities.size() + ' healthcare facilit' + (facilities.size() == 1 ? 'y' : 'ies') + ' in ' + matchedOn + ' "' + locationInput + '": ';
                response.facilityNames = label + String.join(names, ', ');
            }

            results.add(response);
        }

        return results;
    }
}