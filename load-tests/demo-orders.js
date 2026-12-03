import http from 'k6/http';
import { check } from 'k6';

const orders = [
  { category: 'BOOKS', quantity: 1, amountMinor: 1290 },
  { category: 'ELECTRONICS', quantity: 1, amountMinor: 24990 },
  { category: 'HOME', quantity: 2, amountMinor: 3490 },
  { category: 'BOOKS', quantity: 3, amountMinor: 4190 },
  { category: 'HOME', quantity: 1, amountMinor: 5990 },
];

export const options = {
  scenarios: {
    scheduled_orders: {
      executor: 'shared-iterations',
      vus: 1,
      iterations: orders.length,
      maxDuration: '24s',
    },
  },
  thresholds: {
    checks: ['rate==1'],
    http_req_failed: ['rate==0'],
    iterations: ['count==5'],
  },
};

export default function () {
  const order = orders[__ITER];
  const response = http.post(`${__ENV.BASE_URL}/api/orders`, JSON.stringify(order), {
    headers: { 'Content-Type': 'application/json' },
    timeout: '4s',
    redirects: 0,
  });
  const committed = check(response, {
    'order committed': (result) => {
      if (result.status !== 201) return false;
      const body = result.json();
      return body.status === 'CREATED' && typeof body.orderId === 'string';
    },
  });
  if (committed) {
    console.log(JSON.stringify({ orderId: response.json().orderId, category: order.category }));
  }
}
