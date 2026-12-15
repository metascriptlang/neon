// Flutter's LeastSquaresSolver (gestures/lsq_solver.dart @f101991): a weighted least-squares polynomial fit by
// Gram-Schmidt QR, which its VelocityTracker reads a release velocity from.
const PRECISION_ERROR_TOLERANCE = 1e-10;

export struct PolynomialFit {
	coefficients: float64[];
	confidence: float64;
}

function dot(a: float64[], aOffset: int32, b: float64[], bOffset: int32, length: int32): float64 {
	let result = 0.0;
	for (let i: int32 = 0; i < length; i += 1) { result += a[aOffset + i] * b[bOffset + i]; }
	return result;
}

export function solveLeastSquares(x: float64[], y: float64[], w: float64[], degree: int32): PolynomialFit | null {
	const m = x.length as int32;
	if (degree > m) { return null; }
	const n = degree + 1;
	const a: float64[] = [];
	const q: float64[] = [];
	const r: float64[] = [];
	for (let i: int32 = 0; i < n * m; i += 1) { a.push(0.0); q.push(0.0); }
	for (let i: int32 = 0; i < n * n; i += 1) { r.push(0.0); }
	for (let h: int32 = 0; h < m; h += 1) {
		a[h] = w[h];
		for (let i: int32 = 1; i < n; i += 1) { a[i * m + h] = a[(i - 1) * m + h] * x[h]; }
	}
	for (let j: int32 = 0; j < n; j += 1) {
		for (let h: int32 = 0; h < m; h += 1) { q[j * m + h] = a[j * m + h]; }
		for (let i: int32 = 0; i < j; i += 1) {
			const d = dot(q, j * m, q, i * m, m);
			for (let h: int32 = 0; h < m; h += 1) { q[j * m + h] = q[j * m + h] - d * q[i * m + h]; }
		}
		const norm = Math.sqrt(dot(q, j * m, q, j * m, m));
		if (norm < PRECISION_ERROR_TOLERANCE) { return null; }
		const inverseNorm = 1.0 / norm;
		for (let h: int32 = 0; h < m; h += 1) { q[j * m + h] = q[j * m + h] * inverseNorm; }
		for (let i: int32 = 0; i < n; i += 1) { r[j * n + i] = i < j ? 0.0 : dot(q, j * m, a, i * m, m); }
	}
	const wy: float64[] = [];
	for (let h: int32 = 0; h < m; h += 1) { wy.push(y[h] * w[h]); }
	const coefficients: float64[] = [];
	for (let i: int32 = 0; i < n; i += 1) { coefficients.push(0.0); }
	for (let i: int32 = n - 1; i >= 0; i -= 1) {
		let c = dot(q, i * m, wy, 0, m);
		for (let j: int32 = n - 1; j > i; j -= 1) { c -= r[i * n + j] * coefficients[j]; }
		coefficients[i] = c / r[i * n + i];
	}
	let yMean = 0.0;
	for (let h: int32 = 0; h < m; h += 1) { yMean += y[h]; }
	yMean /= m as float64;
	let sumSquaredError = 0.0;
	let sumSquaredTotal = 0.0;
	for (let h: int32 = 0; h < m; h += 1) {
		let term = 1.0;
		let err = y[h] - coefficients[0];
		for (let i: int32 = 1; i < n; i += 1) {
			term *= x[h];
			err -= term * coefficients[i];
		}
		sumSquaredError += w[h] * w[h] * err * err;
		const v = y[h] - yMean;
		sumSquaredTotal += w[h] * w[h] * v * v;
	}
	return {
		coefficients,
		confidence: sumSquaredTotal <= PRECISION_ERROR_TOLERANCE ? 1.0 : 1.0 - sumSquaredError / sumSquaredTotal,
	};
}
