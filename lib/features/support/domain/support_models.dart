import 'package:equatable/equatable.dart';

/// FAQ item representation.
class FaqItem extends Equatable {
  const FaqItem({
    required this.question,
    required this.answer,
    required this.category,
  });

  final String question;
  final String answer;
  final String category;

  @override
  List<Object?> get props => [question, answer, category];
}

/// The questions on the Help page. They say what the website's published policies say (sevo.co.in/terms and
/// sevo.co.in/cancellation-refund). When a policy changes there, change it here too; never promise more than the policy.
abstract final class CalServicesFaqs {
  static const List<FaqItem> all = [
    // Booking & Scheduling
    FaqItem(
      category: 'Booking & Scheduling',
      question: 'How do I book a home service on SEVONIQ?',
      answer:
          'Choose the service on the home screen, select a package, pick a date and time slot, choose your address and how you want to pay, then place the booking.',
    ),
    FaqItem(
      category: 'Booking & Scheduling',
      question: 'Can I reschedule an existing booking?',
      answer:
          'Yes. Rescheduling is free when you ask before the professional sets off for your location. Go to My Bookings, open your booking and tap Reschedule. Some requests are confirmed at once, others after a quick check by our team.',
    ),
    FaqItem(
      category: 'Booking & Scheduling',
      question: 'How do I know which technician is assigned?',
      answer:
          'As soon as a technician accepts your booking you get a notification. Their name, photo and call button then appear on the booking page and the live tracking map.',
    ),
    FaqItem(
      category: 'Booking & Scheduling',
      question: 'When should I share the start OTP?',
      answer: 'Only after the technician has arrived at your door. Sharing the code allows the work to begin.',
    ),

    // Payment & Invoices
    FaqItem(
      category: 'Payment & Invoices',
      question: 'What payment methods are supported?',
      answer:
          'You can pay online by UPI, credit or debit card, net banking or wallet. Cash is also available for many services and grocery orders.',
    ),
    FaqItem(
      category: 'Payment & Invoices',
      question: 'Do I have to pay in advance?',
      answer:
          'Most bookings need no advance. When a service needs a confirmation charge or an advance, the exact amount is shown before you pay, and it is deducted from your final bill.',
    ),
    FaqItem(
      category: 'Payment & Invoices',
      question: 'Can the technician charge for extra work?',
      answer: 'Only after you approve it in the app. No extra work is done or charged without your approval.',
    ),
    FaqItem(
      category: 'Payment & Invoices',
      question: 'Where can I download my GST invoice?',
      answer: 'Once your service is completed and paid, the tax invoice is on the booking page, ready to download.',
    ),

    // Cancellation & Refunds
    FaqItem(
      category: 'Cancellation & Refunds',
      question: 'What is the cancellation policy?',
      answer:
          'Cancelling is free until a professional accepts your booking. After they have set off or arrived, a visit fee may apply. Once the start OTP is shared and work has begun, the booking can no longer be cancelled. Any fee is shown before you confirm. Goods transport has its own fee after a driver is assigned.',
    ),
    FaqItem(
      category: 'Cancellation & Refunds',
      question: 'How long does a refund take?',
      answer:
          'We start approved refunds within 24 to 48 hours. Your bank usually shows the money within 3 to 7 business days, in the account you paid from.',
    ),

    // Safety & Warranty
    FaqItem(
      category: 'Safety & Warranty',
      question: 'Are SEVONIQ technicians verified?',
      answer:
          'We verify the background and check the skills of our service partners. You see the name and photo of your technician in the app before they arrive.',
    ),
    FaqItem(
      category: 'Safety & Warranty',
      question: 'Is there a service guarantee?',
      answer:
          'Completed repair services carry a 30-day guarantee: if the same fault comes back within 30 days, contact us from the booking page. Normal wear and tear is not covered.',
    ),
  ];
}
