public with sharing class HealthcareProviderSearchService {
    public class ProviderSearchRequest {
        @InvocableVariable(required=true)
        public String providerType;
    }

    public class ProviderSearchResult {
        @InvocableVariable
        public String providerId;

        @InvocableVariable
        public String providerName;

        @InvocableVariable
        public String providerType;
    }

    public class ProviderSearchSummaryRequest {
        @InvocableVariable(required=true)
        public String providerType;
    }

    public class ProviderSearchSummaryResult {
        @InvocableVariable
        public String providerResponseText;
    }

    /*@InvocableMethod(label='Search Healthcare Providers by Type')
    public static List<List<ProviderSearchResult>> findProvidersByType(List<ProviderSearchRequest> requests) {
        List<List<ProviderSearchResult>> allResults = new List<List<ProviderSearchResult>>();

        for (ProviderSearchRequest request : requests) {
            List<ProviderSearchResult> results = new List<ProviderSearchResult>();
            if (String.isBlank(request.providerType)) {
                allResults.add(results);
                continue;
            }

            List<HealthcareProvider> providers = [
                SELECT Id, Name, ProviderType
                FROM HealthcareProvider
                WHERE ProviderType = :request.providerType
                LIMIT 50
            ];

            for (HealthcareProvider provider : providers) {
                ProviderSearchResult item = new ProviderSearchResult();
                item.providerId = provider.Id;
                item.providerName = provider.Name;
                item.providerType = provider.ProviderType;
                results.add(item);
            }

            allResults.add(results);
        }

        return allResults;
    }*/

    @InvocableMethod(label='Search Healthcare Provider and return summary text')
    public static List<ProviderSearchSummaryResult> findProvidersByTypeSummary(List<ProviderSearchSummaryRequest> requests) {
        List<ProviderSearchSummaryResult> allSummaryResults = new List<ProviderSearchSummaryResult>();

        for (ProviderSearchSummaryRequest request : requests) {
            ProviderSearchSummaryResult result = new ProviderSearchSummaryResult();
            if (String.isBlank(request.providerType)) {
                result.providerResponseText = 'Please provide a provider type, for example Oncology, Gynecology, or Pediatrics.';
                allSummaryResults.add(result);
                continue;
            }

            List<HealthcareProvider> providers = [
                SELECT Id, Name, ProviderType
                FROM HealthcareProvider
                WHERE ProviderType = :request.providerType
                ORDER BY Name
                LIMIT 20
            ];

            if (providers.isEmpty()) {
                result.providerResponseText = 'No healthcare providers were found for "' + request.providerType + '". Please try a different specialty or provider type.';
            } else {
                List<String> providerNames = new List<String>();
                for (HealthcareProvider provider : providers) {
                    providerNames.add(provider.Name);
                }
                String providerListText = String.join(providerNames, ', ');
                result.providerResponseText = 'Found ' + providers.size() + ' provider' + (providers.size() == 1 ? '' : 's') + ' for "' + request.providerType + '": ' + providerListText + '.';
            }

            allSummaryResults.add(result);
        }

        return allSummaryResults;
    }
}