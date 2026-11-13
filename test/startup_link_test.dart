import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/startup_link.dart';

void main() {
  StartupLink? parse(String s) => StartupLink.parse(s);

  group('every link that the backend, mobile apps and account.kee.pm send', () {
    test('#dest=resetPassword', () {
      expect(parse('#dest=resetPassword')!.destination, StartupDestination.resetPassword);
    });

    test('#dest=resetPasswordConfirm with token and email', () {
      final link = parse(
        '#dest=resetPasswordConfirm,resetAuthToken=aaa.bbb-ccc_ddd.eee,resetEmail=a.b%2Bc@example.com',
      )!;
      expect(link.destination, StartupDestination.resetPasswordConfirm);
      expect(link.resetAuthToken, 'aaa.bbb-ccc_ddd.eee');
      expect(link.resetEmail, 'a.b+c@example.com');
    });

    test('#dest=reset (mailer reminder) behaves as resetPassword, as its email text promises', () {
      expect(parse('#dest=reset')!.destination, StartupDestination.resetPassword);
    });

    test('#dest=register,pfEmail=...', () {
      final link = parse('#dest=register,pfEmail=person@example.com')!;
      expect(link.destination, StartupDestination.register);
      expect(link.prefillEmail, 'person@example.com');
    });

    test('#dest=demo', () {
      expect(parse('#dest=demo')!.destination, StartupDestination.demo);
    });

    test('#pfEmail=...,dest=manageAccount from older mobile apps', () {
      final link = parse('#pfEmail=person@example.com,dest=manageAccount')!;
      expect(link.destination, StartupDestination.manageAccount);
      expect(link.prefillEmail, 'person@example.com');
    });

    test('#dest=managePayment from account.kee.pm', () {
      expect(parse('#dest=managePayment')!.destination, StartupDestination.managePayment);
    });

    test('the web start page\'s links: #dest=register, #dest=signin and #dest=free', () {
      expect(parse('#dest=register')!.destination, StartupDestination.register);
      expect(parse('#dest=signin')!.destination, StartupDestination.signin);
      expect(parse('#dest=free')!.destination, StartupDestination.useWithoutAccount);
    });

    test('#pfEmail=...,dest=signin from the mobile settings screen', () {
      final link = parse('#pfEmail=person@example.com,dest=signin')!;
      expect(link.destination, StartupDestination.signin);
      expect(link.prefillEmail, 'person@example.com');
    });

    test('verification results and the coupon code that Kee Vault 1 understood', () {
      expect(parse('#dest=verificationSuccess')!.destination, StartupDestination.verificationSuccess);
      expect(parse('#dest=verificationFailure')!.destination, StartupDestination.verificationFailure);
      expect(parse('#dest=register,couponCode=PRODHUNT50')!.couponCode, 'PRODHUNT50');
    });
  });

  group('robustness', () {
    test('no fragment or nothing understood gives null', () {
      expect(parse(''), isNull);
      expect(parse('#'), isNull);
      expect(parse('#unknown=1'), isNull);
      expect(parse('#dest=nonsense'), isNull);
      expect(StartupLink.parse(null), isNull);
    });

    test('works without the leading #', () {
      expect(parse('dest=demo')!.destination, StartupDestination.demo);
    });

    test('invalid email addresses and coupon codes are ignored', () {
      final link = parse('#dest=register,pfEmail=not-an-email,couponCode=x y')!;
      expect(link.prefillEmail, isNull);
      expect(link.couponCode, isNull);
      expect(parse('#pfEmail=%E0%A4%A@x.com'), isNull);
    });

    test('items with more or fewer than one "=" are skipped like Kee Vault 1 did', () {
      expect(parse('#dest=demo=extra'), isNull);
      expect(parse('#dest,pfEmail=a@b.co')!.prefillEmail, 'a@b.co');
    });

    test('an unknown destination does not hide other items', () {
      final link = parse('#dest=nonsense,pfEmail=a@b.co')!;
      expect(link.destination, isNull);
      expect(link.prefillEmail, 'a@b.co');
    });

    test('the secret token never appears in toString', () {
      final link = parse('#dest=resetPasswordConfirm,resetAuthToken=SECRETVALUE,resetEmail=a@b.co')!;
      expect(link.toString(), isNot(contains('SECRETVALUE')));
      expect(link.toString(), isNot(contains('a@b.co')));
    });
  });
}
