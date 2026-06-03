/**
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 * Class Name      : Example_Class
 * Author          : <YourName>
 * Created Date    : May 21, 2026
 * Last Modified By: <YourName>
 * Last Modified On: May 21, 2026
 * Description     : Dummy Invocable Apex action with REST callout
 *                   for testing:
 *                   1. Flow Scanner
 *                   2. Integration Scanner
 *
 * Change History  :
 * Date            │ Author       │ Change
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 * May 21, 2026    │ <YourName>   │ Initial version
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 */

public with sharing class Example_Class {

    // =========================================================================
    // REQUEST WRAPPER
    // =========================================================================
    public class Request {

        /**
         * Account Id from Flow
         */
        @InvocableVariable(required=true)
        public Id accountId;

        /**
         * Description value
         */
        @InvocableVariable(required=true)
        public String descriptionText;
    }

    // =========================================================================
    // RESPONSE WRAPPER
    // =========================================================================
    public class Response {

        /**
         * Success / failure message
         */
        @InvocableVariable
        public String message;
    }

    // =========================================================================
    // INVOCABLE METHOD
    // =========================================================================
    @InvocableMethod(
        label='Update Account + REST Callout'
        description='Updates Account and performs REST callout'
    )
    public static List<Response> updateAccountDescription(
        List<Request> requests
    ) {

        List<Response> responses =
            new List<Response>();

        List<Account> accountsToUpdate =
            new List<Account>();

        // ---------------------------------------------------------------------
        // Prepare Account updates
        // ---------------------------------------------------------------------
        for (Request req : requests) {

            if (req.accountId == null) {
                continue;
            }

            Account acc = new Account(
                Id = req.accountId,
                Description = req.descriptionText
            );

            accountsToUpdate.add(acc);
        }

        // ---------------------------------------------------------------------
        // Update Accounts
        // ---------------------------------------------------------------------
        if (!accountsToUpdate.isEmpty()) {
            update accountsToUpdate;
        }

        // ---------------------------------------------------------------------
        // REST API CALLOUT
        // ---------------------------------------------------------------------
        // This is intentionally added so your Integration Scanner
        // can detect:
        // - HttpRequest
        // - Http.send()
        // - Named Credential usage
        //
        // IMPORTANT:
        // Create a Named Credential named:
        // Test_API
        //
        // Example URL:
        // https://jsonplaceholder.typicode.com
        // ---------------------------------------------------------------------
        try {

            HttpRequest req = new HttpRequest();

            // Named Credential endpoint
            req.setEndpoint(
                'callout:Test_API/posts/1'
            );

            req.setMethod('GET');

            req.setHeader(
                'Content-Type',
                'application/json'
            );

            Http http = new Http();

            HttpResponse res =
                http.send(req);

            System.debug(
                'REST Response: ' +
                res.getBody()
            );

        } catch (Exception e) {

            System.debug(
                'REST Callout Error: ' +
                e.getMessage()
            );
        }

        // ---------------------------------------------------------------------
        // Build Flow responses
        // ---------------------------------------------------------------------
        for (Account acc : accountsToUpdate) {

            Response response =
                new Response();

            response.message =
                'Account updated successfully: '
                + acc.Id;

            responses.add(response);
        }

        return responses;
    }

    public static void ccallAPI() {

        HttpRequest req = new HttpRequest();

        // GOOD PRACTICE
        req.setEndpoint(
            'callout:Test_API/posts/1'
        );

        req.setMethod('GET');

        Http http = new Http();

        HttpResponse res =
            http.send(req);

        System.debug(res.getBody());
    }

    public static void callAPI() {

        HttpRequest req = new HttpRequest();

        // BAD PRACTICE
        req.setEndpoint(
            'https://jsonplaceholder.typicode.com/posts/1'
        );

        req.setMethod('GET');

        Http http = new Http();

        HttpResponse res =
            http.send(req);

        System.debug(res.getBody());
    }

}